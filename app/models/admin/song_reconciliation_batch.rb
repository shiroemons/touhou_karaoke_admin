# frozen_string_literal: true

module Admin
  class SongReconciliationBatch
    LIMIT = 50
    InvalidSelection = SongReconciliation::InvalidSelection
    Conflict = SongReconciliation::Conflict

    attr_reader :plans, :conflicts, :rows

    def initialize(query, rows, kind:)
      @query = query
      @kind = kind
      @rows = rows
      @plans = {}
      @conflicts = {}
      ids = rows.values.map { |row| row.fetch('ids') }
      raise InvalidSelection unless rows.size.between?(1, LIMIT) && ids.uniq.size == rows.size
      raise InvalidSelection if kind != 'missing' && ids.flatten.uniq.size != rows.size * 2
    end

    # 対象をすべて検証してから保存する。競合行は残りの行を再確認できるよう個別に記録する。
    def prepare!(inputs: {}, columns: [], lock: false)
      pairs = @query.find_many(rows.values.map { |row| row.fetch('ids') }, lock:)
      targets = @kind == 'urls' ? pairs.values.flat_map(&:entries).map(&:song) : pairs.values.filter_map { |pair| pair.target&.song }
      candidates = @query.for_songs(targets)
      counts = candidates.filter_map { |pair| pair.target&.song&.id }.tally
      url_counts = candidates.select(&:urls_only?).flat_map { |pair| pair.ids.values }.tally
      codes = pairs.values.flat_map(&:codes) + inputs.values.flat_map { |input| input.fetch('codes', []) }
      codes.concat(rows.values.flat_map { |row| row.dig('selection', 'codes') || [] })
      catalog = SongReconciliation.catalog(codes, lock:)
      rows.each do |key, row|
        pair = pairs[row.fetch('ids')]
        yield pair if pair && block_given?
        label = pair ? "「#{pair.dam.song.title}」" : "候補 #{key.to_i + 1}"
        raise Conflict, '現在はこの照合の対象外です。' unless pair && pair.kind == @kind
        raise Conflict, 'コピー元を一つに絞れません。個別に確認してください。' if pair.target && counts[pair.target.song.id] != 1
        raise Conflict, 'URLの補完候補が一意に決まりません。個別に確認してください。' if pair.urls_only? && pair.ids.values.any? { |id| url_counts[id] != 1 }

        plan = SongReconciliation.new(pair, catalog:)
        raise Conflict, '登録されている原曲を確認できません。' unless plan.eligible?
        raise Conflict, '曲や原曲の登録内容が一覧表示後に変わりました。' unless plan.fingerprint == row.fetch('before')

        previous = row['selection']
        input = inputs[key] || previous
        input ||= { 'mode' => 'copy', 'codes' => pair.source.codes, 'columns' => columns & plan.available_urls.keys } if pair.target
        input ||= { 'mode' => 'urls', 'columns' => plan.available_urls.keys } if pair.urls_only?
        raise InvalidSelection unless input

        plan.select!(mode: input['mode'], codes: input.fetch('codes', []), columns: input.fetch('columns', []))
        raise Conflict, '反映する内容がプレビューと一致しません。' if previous && !inputs.key?(key) && plan.fingerprint != row.fetch('state')

        plans[key] = plan
      rescue Conflict => e
        conflicts[key] = "#{label}　#{e.message}"
      rescue InvalidSelection
        raise unless previous && !inputs.key?(key)

        conflicts[key] = "#{label}　選択した内容を反映できなくなりました。"
      end
      raise Conflict if conflicts.any?

      self
    end

    def confirmed_rows
      plans.to_h do |key, plan|
        [key, rows.fetch(key).merge('state' => plan.fingerprint, 'selection' => plan.selection.stringify_keys)]
      end
    end

    def changes
      plans.values.flat_map(&:changes)
    end

    def summary
      list = changes
      return "#{plans.size}組・配信曲#{list.size}曲　URL#{list.sum { |c| c.urls.size }}件追加" if @kind == 'urls'

      "#{plans.size}組・配信曲#{list.size}曲　原曲#{list.sum { |c| c.added.size }}件追加・#{list.sum { |c| c.removed.size }}件解除、URL#{list.sum { |c| c.urls.size }}件追加"
    end

    def save!(actor_name:, same_song:, remove:)
      raise Conflict unless plans.size == rows.size && conflicts.empty?
      raise InvalidSelection unless same_song.sort == plans.select { |_, plan| plan.pair.reference? }.keys.sort
      raise InvalidSelection unless remove.sort == plans.select { |_, plan| plan.removes? }.keys.sort

      operation_id = SecureRandom.uuid
      plans.each_value { |plan| plan.save!(actor_name:, operation_id:) }
    end
  end
end

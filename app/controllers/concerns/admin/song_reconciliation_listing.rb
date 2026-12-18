# frozen_string_literal: true

module Admin
  module SongReconciliationListing
    private

    def query
      @query ||= SongReconciliationQuery.new(policy_scope(Song))
    end

    def verifier
      Rails.application.message_verifier(:song_reconciliation)
    end

    def purpose(step)
      session[:song_reconciliation] ||= SecureRandom.hex(16)
      "v1/#{step}/#{session[:song_reconciliation]}"
    end

    def verified(step)
      verifier.verified(scalar_param(:token).to_s, purpose: purpose(step)) || raise(SongReconciliation::Conflict)
    end

    def load_listing(previous: {})
      authorize Song, :index?
      pairs = query.pairs
      # 検索語や起点の曲で他のコピー元が隠れても、一意な候補として扱わない。
      @source_counts = pairs.filter_map { |pair| pair.target&.song&.id }.tally
      @url_counts = pairs.select(&:urls_only?).flat_map { |pair| pair.ids.values }.tally
      @excluded_count = SongReconciliationExclusion.visible_to(policy_scope(Song)).count
      pairs.select! { |pair| pair.ids.value?(@origin.id) } if @origin
      pairs.select! { |pair| pair.matches?(@filters[:q]) } if @filters[:q]
      @missing_count = pairs.filter_map { |pair| pair.target&.song&.id }.uniq.size
      @different_count = pairs.count { |pair| !pair.copy? }
      @urls_count = pairs.count(&:urls_only?)
      @kind = @filters[:kind] || %w[missing different urls].find { |kind| pairs.any? { |pair| pair.kind == kind } } || 'missing'
      @filters[:kind] = @kind
      pairs.select! { |pair| pair.kind == @kind }
      @confidence_counts = pairs.map(&:confidence).tally
      pairs.select! { |pair| pair.confidence == @filters[:confidence] } if @filters[:confidence]
      pairs.sort_by! { |pair| [SongTitleMatcher::LEVELS.keys.index(pair.confidence), pair.ids.values] }
      groups = pairs.group_by { |pair| pair.target&.song&.id || pair.ids }
      rows = groups.values.sort_by { |group| [-group.flat_map(&:entries).map { |entry| entry.song.created_at }.max.to_f, group.first.ids.values] }
      @window = PageWindow.new(requested: @filters[:page], total_count: rows.size, per_page: SongReconciliationBatch::LIMIT)
      @groups = rows.slice(@window.offset, @window.per_page)
      prepare_batch(previous)
    end

    def prepare_batch(previous)
      pairs = @groups.flatten
      @originals = SongReconciliation.catalog(pairs.flat_map(&:codes))
      @batch_keys = {}
      @batch_url_columns = {}
      @exclusion_tokens = {}
      @restored = {}
      rows = {}
      # 表示後に読み直した別の内容で除外や一括操作を許可しないよう、カードと同じ取得結果に署名する。
      pairs.each_with_index do |pair, index|
        next unless pair.entries.all? { |entry| policy(entry.song).show? }

        plan = SongReconciliation.new(pair, catalog: @originals)
        row = { 'ids' => pair.ids.values, 'before' => plan.fingerprint }
        if pair.entries.all? { |entry| policy(entry.song).update? }
          data = row.merge('filters' => @filters.stringify_keys)
          @exclusion_tokens[pair.ids] = verifier.generate(data, purpose: purpose(:exclude), expires_in: 15.minutes)
        end
        next unless plan.eligible?
        next if pair.target && @source_counts.fetch(pair.target.song.id) > 1
        next if pair.urls_only? && pair.ids.values.any? { |id| @url_counts.fetch(id) > 1 }

        key = index.to_s
        @batch_keys[pair.ids] = key
        @batch_url_columns[key] = plan.available_urls.keys if pair.copy?
        rows[key] = row
        old = previous[row['ids']]
        @restored[key] = old.fetch('selection') if old && old['before'] == row['before']
      end
      flash.now[:alert] = I18n.t('admin.song_reconciliation.reselected') if @restored.size < previous.size
      @batch_token = batch_token(:batch_list, rows)
      load_extra_originals if @kind == 'different'
    end

    def load_extra_originals
      @extra_originals = OriginalSong.non_duplicated.where.not(title: Song::ORIGINAL_OR_OTHER_TITLES).preload(:original).order(:title, :code).to_a
    end

    def batch_token(step, rows)
      verifier.generate({ 'rows' => rows, 'filters' => @filters.stringify_keys, 'columns' => @columns || [] },
                        purpose: purpose(step), expires_in: 15.minutes)
    end
  end
end

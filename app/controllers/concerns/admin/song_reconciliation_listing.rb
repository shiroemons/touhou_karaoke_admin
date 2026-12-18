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

    def load_listing
      authorize Song, :index?
      pairs = query.pairs
      # 検索語や起点の曲で他のコピー元が隠れても、一意な候補として扱わない。
      @source_counts = pairs.filter_map { |pair| pair.target&.song&.id }.tally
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
      @window = PageWindow.new(requested: @filters[:page], total_count: rows.size, per_page: 50)
      @groups = rows.slice(@window.offset, @window.per_page)
      @originals = SongReconciliation.catalog(@groups.flatten.flat_map(&:codes))
    end
  end
end

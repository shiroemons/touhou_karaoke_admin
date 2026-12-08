require 'test_helper'

module Admin
  class OperationChangeSummaryTest < ActiveSupport::TestCase
    test 'summarizes created records by resource label' do
      summary = OperationChangeSummary.new(resources: [ResourceRegistry.fetch(:display_artist)])
      baseline = summary.snapshot
      started_at = 1.second.ago

      create_display_artist

      assert_includes summary.summarize(baseline:, started_at:), 'アーティスト 追加1件'
    end

    test 'returns no changes message when tracked records are unchanged' do
      summary = OperationChangeSummary.new(resources: [ResourceRegistry.fetch(:display_artist)])
      baseline = summary.snapshot

      assert_equal OperationChangeSummary::NO_CHANGES_MESSAGE, summary.summarize(baseline:, started_at: Time.current)
    end

    # 全体更新では JOYSOUND と DAM が並列に走る。もう片方の追加を自分の追加と数えると、取得を余分に繰り返す
    test 'counts only the changes of the given karaoke type' do
      dam, joysound, all = ['DAM', 'JOYSOUND', nil].map { |karaoke_type| OperationChangeSummary.new(karaoke_type:) }
      baselines = Prosopite.pause { [dam, joysound, all].index_with(&:snapshot) }
      started_at = Time.current # 過去にずらすと、直前に投入された fixtures まで追加として数える

      create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND'), karaoke_type: 'JOYSOUND')
      JoysoundSong.create!(display_title: '候補／歌手', url: 'https://example.com/joysound/candidate')

      Prosopite.pause do
        created_counts = baselines.map { |summary, baseline| summary.metadata(baseline:, started_at:)[:created_count] }
        assert_equal [0, 3, 3], created_counts
        assert_equal OperationChangeSummary::NO_CHANGES_MESSAGE, dam.summarize(baseline: baselines[dam], started_at:)
      end
    end

    test 'every model that belongs to one karaoke type is scoped to it' do
      shared = %w[Original OriginalSong Circle]
      unscoped = ResourceRegistry.all.values.map(&:model).uniq.reject { |model| model.column_names.include?('karaoke_type') }.map(&:name)

      assert_equal unscoped.sort, (shared + OperationChangeSummary::MODEL_KARAOKE_TYPES.keys).sort
    end
  end
end

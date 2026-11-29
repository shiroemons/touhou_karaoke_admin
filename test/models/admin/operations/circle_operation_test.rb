# frozen_string_literal: true

require 'test_helper'

module Admin
  module Operations
    class CircleOperationTest < ActiveSupport::TestCase
      DELETE = { operation_fields: { dry_run: '0', export_tsv: '0' } }.freeze
      SKIPPED_NOTE = '1件は、消す直前にアーティストが付いたか、すでになかったので、そのままにしました。'

      # 読んでから消すまでの間にアーティストが付いたサークルは、確かめ直して残す（付けたばかりの紐付けごと消さない）
      test 'a circle that got an artist after it was read is kept' do
        empty = Circle.create!(name: '消える空のサークル')
        linked = Circle.create!(name: '付いたばかりのサークル')
        linked.display_artists << create_display_artist
        stale = -> { Circle.where(id: [empty.id, linked.id]) }

        result = with_singleton_method(Circle, :deletion_candidates, stale) do
          CircleOperation.new(params: DELETE).cleanup_empty_circles
        end

        assert_not Circle.exists?(empty.id)
        assert Circle.exists?(linked.id)
        assert_equal 1, linked.display_artists.count
        assert_equal "空のサークルを削除しました。削除件数: 1件。#{SKIPPED_NOTE}TSVは出力していません。", result.message
      end

      test 'a circle already deleted by someone else is skipped' do
        gone = Circle.create!(name: '先に消されたサークル')
        # 消される前に読んだ配列を返す。消すのは、別の人（別のインスタンス）
        stale_relation = Struct.new(:records) do
          def order(*) = self
          def to_a = records
        end.new([Circle.find(gone.id)])
        gone.destroy!

        result = with_singleton_method(Circle, :deletion_candidates, -> { stale_relation }) do
          CircleOperation.new(params: DELETE).cleanup_empty_circles
        end

        assert_equal "空のサークルを削除しました。削除件数: 0件。#{SKIPPED_NOTE}TSVは出力していません。", result.message
      end
    end
  end
end

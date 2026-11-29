require 'csv'

module Admin
  module Operations
    # サークルの操作。空のサークル（アーティストも曲もない）を、孤立アーティストの削除と同じ形でまとめて消す。
    # 既定はプレビューのみ。詳細から 1 件ずつ消すしかなかった（ホームの「空のサークル」の掃除候補）
    class CircleOperation < BaseOperation
      CIRCLE_EXPORT_COLUMNS = %w[id name].freeze

      def initialize(params:)
        super()
        @params = params
      end

      def cleanup_empty_circles(progress: nil)
        records = Circle.deletion_candidates.order(:name, :id).to_a
        return message('削除対象のレコードはありませんでした。') if records.empty?

        dry_run = dry_run?
        export_tsv = ActiveModel::Type::Boolean.new.cast(@params.dig(:operation_fields, :export_tsv))
        reporter = progress_reporter(progress, dry_run)
        reporter&.start(total: records.size)
        deleted = records.each.with_index(1).select do |record, index|
          kept = dry_run || destroy_if_still_empty(record)
          reporter&.advance(current: index, total: records.size, force: true) if (index % 10).zero? || index == records.size
          kept
        end.map(&:first)
        deleted_records = deleted.map { |record| { id: record.id, name: record.name } }

        return download(generate_circles_tsv(deleted_records), dry_run ? 'preview_deleted_empty_circles.tsv' : 'deleted_empty_circles.tsv') if export_tsv

        action = dry_run ? 'プレビューのみ実行しました。DBは変更していません。削除対象を確認しました' : '空のサークルを削除しました'
        skipped = records.size - deleted.size
        skipped_note = skipped.positive? ? "#{skipped}件は、消す直前にアーティストが付いたか、すでになかったので、そのままにしました。" : ''
        message("#{action}。#{dry_run ? '削除予定件数' : '削除件数'}: #{deleted_records.size}件。#{skipped_note}TSVは出力していません。")
      end

      private

      # 読んでから消すまでの間に、アーティストに付けられたサークルは消さない（消すと、付けたばかりの紐付けごと消える）。
      # FOR UPDATE は、付けるときの外部キーの確かめ（FOR KEY SHARE）と待ち合うので、付けるのが先なら残し、消すのが先なら付けるほうが断られる
      # 1 件ずつ押さえて確かめ直すのは本質的に逐次なので、N+1 検知の対象外にする
      def destroy_if_still_empty(record)
        NPlusOneDetection.pause { lock_and_destroy_if_empty(record) }
      end

      def lock_and_destroy_if_empty(record)
        record.with_lock do
          next false unless record.deletion_candidate?

          record.destroy!
          true
        end
      rescue ActiveRecord::RecordNotFound
        false
      end

      def progress_reporter(progress, dry_run)
        return unless progress

        Admin::ProgressReporter.new(
          progress:,
          status: dry_run ? '空のサークル確認中' : '空のサークル削除中',
          label: dry_run ? 'アーティストも曲もないサークルを確認しています' : 'アーティストも曲もないサークルを削除しています'
        )
      end

      def generate_circles_tsv(records)
        CSV.generate(col_sep: "\t") do |csv|
          csv << CIRCLE_EXPORT_COLUMNS
          records.each { |record| csv << [record[:id], record[:name]] }
        end
      end

      def dry_run?
        ActiveModel::Type::Boolean.new.cast(@params.dig(:operation_fields, :dry_run))
      end
    end
  end
end

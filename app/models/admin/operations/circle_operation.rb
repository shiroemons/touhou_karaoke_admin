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
        deleted_records = records.map { |record| { id: record.id, name: record.name } }
        reporter = progress_reporter(progress, dry_run)
        reporter&.start(total: records.size)
        records.each.with_index(1) do |record, index|
          record.destroy! unless dry_run
          reporter&.advance(current: index, total: records.size, force: true) if (index % 10).zero? || index == records.size
        end

        return download(generate_circles_tsv(deleted_records), dry_run ? 'preview_deleted_empty_circles.tsv' : 'deleted_empty_circles.tsv') if export_tsv

        action = dry_run ? 'プレビューのみ実行しました。DBは変更していません。削除対象を確認しました' : '空のサークルを削除しました'
        message("#{action}。#{dry_run ? '削除予定件数' : '削除件数'}: #{deleted_records.size}件。TSVは出力していません。")
      end

      private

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

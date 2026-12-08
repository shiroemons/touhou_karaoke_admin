module Admin
  module Operations
    class KaraokeCandidateOperation < BaseOperation
      # 候補は URL で見分けるので、貼られた URL の余分なクエリなどを除き、一覧から登録した候補と同じ形にそろえる。
      # そのまま保存すると、同じ曲が別の候補になる
      DAM_SONG_URL_PATTERN = /\A#{Regexp.escape(Constants::Karaoke::Dam::SONG_URL)}\d+-\d+(?=[&#]|\z)/
      JOYSOUND_SONG_URL_PATTERN = %r{\A#{Regexp.escape(Constants::Karaoke::Joysound::SEARCH_URL)}/\d+(?=/?(?:[?#]|\z))}

      def initialize(params:)
        super()
        @params = params
      end

      def fetch_dam_song(progress: nil)
        url = @params.dig(:operation_fields, :dam_song_url).to_s.strip[DAM_SONG_URL_PATTERN]
        raise OperationRunner::InputError, 'DAMの楽曲URLではありません。' unless url

        Admin::ProgressReporter.report(progress:, percentage: 25, status: 'DAM候補追加中', label: '指定URLからDAM候補を取得しています')
        raise OperationRunner::InputError, 'DAMに曲のページが見つかりません。配信が終わったか、URLが間違っています。' unless DamSong.fetch_dam_song(url)

        Admin::ProgressReporter.report(progress:, percentage: 96, status: 'DAM候補追加中', label: 'DAM候補の保存が完了しました')
        message('DAM候補を追加しました。')
      end

      def fetch_joysound_detail(progress: nil)
        url = @params.dig(:operation_fields, :joysound_url).to_s.strip[JOYSOUND_SONG_URL_PATTERN]
        raise OperationRunner::InputError, 'JOYSOUNDの楽曲URLではありません。' unless url

        Admin::ProgressReporter.report(progress:, percentage: 25, status: 'JOYSOUND候補追加中', label: '指定URLからJOYSOUND候補を取得しています')
        raise OperationRunner::InputError, 'JOYSOUNDに曲のページが見つかりません。URLを確認してください。' unless JoysoundSong.fetch_joysound_song_direct(url:)

        Admin::ProgressReporter.report(progress:, percentage: 96, status: 'JOYSOUND候補追加中', label: 'JOYSOUND候補の保存が完了しました')
        message('JOYSOUND候補を追加しました。')
      end
    end
  end
end

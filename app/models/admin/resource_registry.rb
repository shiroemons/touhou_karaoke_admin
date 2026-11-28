# frozen_string_literal: true

module Admin
  # リソースの定義の一覧。型（Resource・Field・List など）は、Zeitwerk が名前で見つけられるよう 1 つずつファイルに置く
  class ResourceRegistry
    FULL_JOYSOUND_MUSIC_POST_MAINTENANCE_DESCRIPTION = OperationDescriptions::FULL_JOYSOUND_MUSIC_POST_MAINTENANCE
    FETCH_JOYSOUND_TOUHOU_SONGS_DESCRIPTION = OperationDescriptions::FETCH_JOYSOUND_TOUHOU_SONGS
    OPERATION_DESCRIPTIONS = OperationDescriptions::ALL

    class << self
      include ResourceRegistryDefinitions

      def all
        @all ||= build_resources.index_by(&:key)
      end

      def fetch(key)
        all.fetch(key.to_sym)
      end
    end
  end
end

require 'test_helper'

module Admin
  class JoysoundPreviewsControllerTest < ActionDispatch::IntegrationTest
    test 'the card shows the page as text in its own frame, and may be reused for a while' do
      result = JoysoundPagePreview::Result.new(state: :found, title: '<b>曲名</b>', reading: nil, rows: [%w[作曲 ZUN]])

      preview(result) { get admin_joysound_preview_path(kind: 'song', id: '1086911') }

      assert_response :success
      assert_equal 'max-age=600, private', response.headers['Cache-Control']
      # 相手のページの文字は、HTML として解釈しない
      assert_select 'turbo-frame#admin-joysound-preview-song-1086911 p', text: '<b>曲名</b>'
      assert_select 'turbo-frame dt', text: '作曲'
      assert_select 'turbo-frame dd', text: 'ZUN'
      assert_select 'body.app-body', 0
    end

    test 'a missing page and a failure keep the frame, and are not reused' do
      { missing: /ページが見つかりません/, failed: /読み込めませんでした/ }.each do |state, message|
        result = JoysoundPagePreview::Result.new(state:, title: nil, reading: nil, rows: [])

        preview(result) { get admin_joysound_preview_path(kind: 'artist', id: '225045') }

        assert_response :success
        assert_equal 'no-store', response.headers['Cache-Control']
        assert_select 'turbo-frame#admin-joysound-preview-artist-225045 p', text: message
      end
    end

    # 外のページを読むので、決まった種類と数字の ID のほかは、読みに行く前に断る
    test 'only the known kinds and numeric IDs are accepted' do
      asked = []
      with_singleton_method(JoysoundPagePreview, :fetch, ->(*args) { asked << args }) do
        %w[title/36111 song/abc song/12345678901 song/1%0A2 song/..%2Fartist song].each do |path|
          get "/admin/joysound_preview/#{path}"

          assert_response :not_found, path
        end
      end

      assert_empty asked
    end

    private

    def preview(result, &)
      with_singleton_method(JoysoundPagePreview, :fetch, ->(_kind, _id) { result }, &)
    end
  end
end

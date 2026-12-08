require 'test_helper'

module Admin
  class LinkPreviewsHelperTest < ActionView::TestCase
    include Admin::IconsHelper
    include Turbo::FramesHelper

    # 外へのリンクは http・https のときだけ。javascript: などは押せる形にしない
    test 'external links are made only for http and https' do
      render html: admin_external_link('https://example.com/?a=1&b=2')
      assert_select 'a[href="https://example.com/?a=1&b=2"][target="_blank"][rel="noopener"]'
      assert_select '[data-link-preview]', false, '見せ方の分からないリンクには、プレビューを付けない'

      render html: admin_external_link('javascript:alert(1)')
      assert_select 'a', false
      assert_includes rendered, 'javascript:alert(1)'
    end

    # プレビューの中身はリンクの外に置く（リンクの名前は URL のまま）
    test 'a link with a preview keeps its URL as its only name' do
      url = 'https://www.youtube.com/watch?v=D1HAsA0_tBQ'

      render html: admin_external_link(url)

      assert_select '[data-link-preview="YouTube"]' do
        assert_select '> a', text: url, count: 1
        assert_select 'a *', 0
        assert_select '> template iframe', 1
      end
    end

    test 'a player gets only what it needs' do
      render html: admin_external_link('https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn')

      iframe = css_select('template iframe').first
      assert_equal LinkPreview::PLAYER_SANDBOX, iframe['sandbox']
      assert_equal 'encrypted-media; fullscreen', iframe['allow']
      assert_equal 'strict-origin-when-cross-origin', iframe['referrerpolicy']
      assert_equal '--player-height: 152px', iframe['style']
      assert_equal 'Spotifyのプレビュー', iframe['title']
    end

    # 空の sandbox は「何も許さない」。属性ごと消えると、逆に全部許してしまう
    test 'a static page cannot run scripts or be operated' do
      render html: admin_external_link('https://musicpost.joysound.com/music/musicId:111606')

      assert_select 'template .preview-page[inert] iframe[sandbox=""]:not([allow])', 1
    end

    test 'a joysound link asks our own server for a card' do
      render html: admin_external_link('https://www.joysound.com/web/search/artist/225045')

      assert_select 'template iframe', 0
      assert_select 'template turbo-frame#admin-joysound-preview-artist-225045[src=?]', admin_joysound_preview_path(kind: 'artist', id: '225045')
    end

    test 'the copy button names the link it copies' do
      render html: admin_copyable_link('https://example.com/', 'YouTube')

      assert_select 'a[href="https://example.com/"]'
      assert_select 'button[type="button"][aria-label="YouTube の URL をコピー"][data-clipboard-text-value="https://example.com/"]'
    end
  end
end

require 'application_system_test_case'

class AdminResourcesTest < ApplicationSystemTestCase
  driven_by :rack_test

  setup do
    original = create_original(title: '東方紅魔郷', short_title: '紅')
    original_song = create_original_song(original:, title: '赤より紅い夢')
    artist = create_display_artist(name: 'ZUN', name_reading: 'ずん')
    @song = create_song(display_artist: artist, title: 'Karaoke Song System Test')
    @song.original_songs << original_song
  end

  test 'admin dashboard links to songs index' do
    visit admin_root_path

    assert_selector 'h1', text: 'ホーム'
    click_on '配信曲', match: :first

    assert_current_path admin_songs_path, ignore_query: true
    assert_text '配信曲'
    assert_text @song.title
  end

  # JavaScript なしでも、検索・条件の解除・詳細への移動ができる（フォームとボタンはどれも普通の GET）
  test 'songs index supports search clear and show navigation' do
    other_song = create_song(title: 'Unmatched System Test Song')

    visit admin_songs_path
    assert_text @song.title
    assert_text other_song.title

    fill_in 'q', with: @song.title
    click_button '検索'

    assert_text @song.title
    assert_no_text other_song.title

    click_button 'すべて解除'
    assert_text other_song.title

    click_on @song.title
    assert_current_path admin_song_path(@song), ignore_query: true
    assert_text @song.title
    assert_text '赤より紅い夢'
  end

  test 'songs index keeps filters sort and pagination together' do
    original = create_original(title: '東方妖々夢', short_title: '妖')
    original_song = create_original_song(original:, title: '幽雅に咲かせ、墨染の桜')
    dam_artist = create_display_artist(karaoke_type: 'DAM', name: 'Combo DAM Artist')
    joysound_artist = create_display_artist(karaoke_type: 'JOYSOUND', name: 'Combo JOYSOUND Artist')

    51.times do |index|
      song = create_song(display_artist: dam_artist, karaoke_type: 'DAM', title: format('Combo Filter Song %02d', index + 1))
      song.original_songs << original_song
    end
    create_song(display_artist: joysound_artist, karaoke_type: 'JOYSOUND', title: 'Combo Filter Song JOYSOUND')
    conditions = { sort: 'title', direction: 'asc', q: 'Combo Filter', filters: { karaoke_type: 'dam', original_link: 'linked' } }

    visit admin_songs_path(conditions)

    assert_text 'Combo Filter Song 01'
    assert_text 'Combo Filter Song 50'
    assert_no_text 'Combo Filter Song 51'
    assert_no_text 'Combo Filter Song JOYSOUND'

    click_on '次へ'

    assert_text 'Combo Filter Song 51'
    assert_no_text 'Combo Filter Song 01'
    assert_current_path admin_songs_path(conditions.merge(page: 2)), ignore_query: false
  end

  test 'infinite scroll next url preserves index query' do
    25.times { |index| Circle.create!(name: format('Infinite Filter Circle %02d', index + 1)) }

    visit admin_circles_path(
      view_mode: 'infinite',
      per_page: 24,
      sort: 'name',
      direction: 'asc',
      q: 'Infinite Filter',
      filters: { deletion_candidate: 'only' }
    )

    next_url = find('[data-admin-infinite-scroll]')['data-next-url']

    assert_includes next_url, 'partial=rows'
    assert_includes next_url, 'page=2'
    assert_includes next_url, 'view_mode=infinite'
    assert_includes next_url, 'sort=name'
    assert_includes next_url, 'direction=asc'
    assert_includes next_url, 'q=Infinite+Filter'
    assert_includes next_url, 'filters%5Bdeletion_candidate%5D=only'
  end
end

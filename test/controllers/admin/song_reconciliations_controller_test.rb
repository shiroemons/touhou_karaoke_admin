require 'test_helper'

module Admin
  class SongReconciliationsControllerTest < ActionDispatch::IntegrationTest
    DIALOG = { 'Turbo-Frame' => 'admin-edit-dialog-frame' }.freeze
    URLS = {
      youtube_url: 'https://www.youtube.com/watch?v=D1HAsA0_tBQ',
      nicovideo_url: 'https://www.nicovideo.jp/watch/sm44101394',
      apple_music_url: 'https://music.apple.com/jp/album/name/1438499549?i=1438499550',
      youtube_music_url: 'https://music.youtube.com/watch?v=Ep7RPVcQVxY',
      spotify_url: 'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn',
      line_music_url: 'https://music.line.me/webapp/track/mt00000000142e7339'
    }.freeze

    setup do
      circle = Circle.create!(name: '照合テスト')
      @dam = create_song(title: 'ABC', **URLS)
      @joy = create_song(display_artist: create_display_artist(karaoke_type: 'JOYSOUND'), title: 'ＡＢＣ《本人映像》', song_number: '654321', updated_at: 2.months.ago)
      [@dam, @joy].each { |song| song.display_artist.circles << circle }
      @first = create_original_song(title: '共通')
      @second = create_original_song(title: '追加')
      @dam.original_songs = [@first, @second]
      @ids = { dam_id: @dam.id, joy_id: @joy.id }
    end

    test 'URL only confirmation accepts multiple services selected in display order' do
      @joy.original_songs = [@first, @second]
      preview(mode: 'urls', codes: [], columns: URLS.keys.map(&:to_s))
      apply(form_token)
      assert_response :redirect
      assert_equal URLS.stringify_keys, @joy.reload.slice(*URLS.keys)
    end

    test 'matching originals allow filling both directions without replacing any links or originals' do
      @joy.original_songs = [@second, @first]
      @dam.update!(spotify_url: '')
      @joy.update!(spotify_url: URLS[:spotify_url], youtube_url: 'https://www.youtube.com/watch?v=Ep7RPVcQVxY')
      links = SongsOriginalSong.where(song_id: @ids.values).order(:id).ids
      get admin_song_reconciliations_path(kind: 'urls', q: '照合テスト')
      assert_select 'article [data-copy-services="1"]', text: /DAMにURL.*Spotify/m
      assert_select 'article [data-copy-services="4"]', text: /JOYSOUNDにURL/
      comparison = open_pair
      assert_select 'input[name="codes[]"]', count: 0
      assert_select 'input[name="columns[]"][checked]', count: 5
      assert_select 'input[value=youtube_url]', count: 0
      post preview_admin_song_reconciliations_path(@ids), params: { token: comparison, mode: 'urls', columns: %w[spotify_url nicovideo_url] }
      assert_response :success
      assert_select '[data-reconciliation-change]', count: 2
      assert_empty @dam.reload.spotify_url
      assert_empty @joy.reload.nicovideo_url
      assert_difference 'ChangeLog.count', 2 do
        apply(form_token)
        assert_response :redirect
      end
      assert_equal links, SongsOriginalSong.where(song_id: @ids.values).order(:id).ids
      assert_equal URLS[:spotify_url], @dam.reload.spotify_url
      assert_equal URLS[:nicovideo_url], @joy.reload.nicovideo_url
      assert_equal 'https://www.youtube.com/watch?v=Ep7RPVcQVxY', @joy.youtube_url
      assert_empty @joy.apple_music_url
      ChangeLog.where(record_id: @ids.values).each do |log|
        assert_equal 'URL補完', log.changed_fields.dig('reconciliation', 'label')
        assert_not log.changed_fields.key?('original_songs')
      end
    end

    [{ mode: 'urls' }, { mode: 'urls', codes: ['unrelated'], columns: ['youtube_url'] }, { mode: 'dam' }].each do |fields|
      test "URL only rejects invalid selection #{fields.inspect}" do
        @joy.original_songs = [@first, @second]
        post preview_admin_song_reconciliations_path(@ids), params: fields.merge(token: open_pair)
        assert_response :unprocessable_content
        assert_empty @joy.reload.youtube_url
      end
    end

    test 'the dialog previews without navigating and refreshes the filtered listing after confirmation' do
      ids = @ids.merge(q: '照合テスト', kind: 'missing')
      get admin_song_reconciliations_path(q: '照合テスト')
      assert_select 'a[data-turbo-frame="admin-edit-dialog-frame"][data-turbo="true"][href=?]', new_admin_song_reconciliation_path(ids)
      get new_admin_song_reconciliation_path(ids), headers: DIALOG
      assert_select '#admin-main', count: 0
      assert_select 'turbo-frame#admin-edit-dialog-frame form[data-dialog-preview]'
      assert_select '#reconciliation-preview'
      selection = { token: form_token, mode: 'copy', codes: [@first.code], columns: ['youtube_url'] }
      post preview_admin_song_reconciliations_path(ids), params: selection, headers: DIALOG
      assert_response :success
      assert_select 'turbo-stream[action="update"][target="reconciliation-preview"] [data-reconciliation-change]', text: /URL 1件追加/
      assert_empty @joy.reload.original_songs
      assert_empty @joy.youtube_url
      post admin_song_reconciliations_path(ids), params: { token: form_token, confirm: '1' }, headers: DIALOG
      assert_response :success
      assert_select 'turbo-stream[action="replace"][target="reconciliation-list"] #reconciliation-list' do
        assert_select 'input[name=q][value="照合テスト"]'
        assert_select 'article', count: 0
      end
      assert_select '[data-admin-toast]', text: /原曲を更新しました/
      assert_equal [@first.code], @joy.reload.original_song_ids
      assert_equal URLS[:youtube_url], @joy.youtube_url
    end

    test 'invalid dialog preview stays in the frame without writing' do
      post preview_admin_song_reconciliations_path(@ids), params: { token: open_pair, mode: 'copy' }, headers: DIALOG
      assert_response :unprocessable_content
      assert_select 'turbo-frame#admin-edit-dialog-frame [role=alert]'
      assert_select '#admin-main', count: 0
      assert_empty @joy.reload.original_songs
    end

    test 'lists candidates from both songs and groups multiple sources by target' do
      source = create_song(title: 'abc', display_artist: @dam.display_artist)
      source.original_songs << @second
      get admin_song_reconciliations_path(q: '照合テスト 654321', page: 500)
      assert_response :success
      assert_select '[data-reconciliation-group]', count: 1
      assert_select 'article', count: 2
      assert_select 'a', text: '未設定を補完（1曲）'
      assert_select 'a[href=?]', admin_song_path(@dam)
      get admin_song_path(@dam)
      assert_select 'a[href=?]', admin_song_reconciliations_path(song_id: @dam.id), text: '他機種と照合（1件）'
      get admin_song_path(@joy)
      assert_select 'a[href=?]', admin_song_reconciliations_path(song_id: @joy.id), text: '他機種から補完（2件）'
      get admin_karaoke_song_bulk_edit_path
      assert_select 'a[href=?]', admin_song_reconciliations_path(song_id: @joy.id)
    end

    test 'confidence filter keeps the strongest candidate first and preserves the search on return' do
      @dam.update!(title: 'Alegro')
      @joy.update!(title: 'Alegro')
      source = create_song(title: 'Alegro?', display_artist: @dam.display_artist)
      source.original_songs << @second
      get admin_song_reconciliations_path(q: 'Alegro')
      assert_select 'a', text: '未設定を補完（1曲）'
      assert_select 'a', text: '参考候補（1組）'
      assert_equal %w[high reference], css_select('article [data-confidence]').pluck('data-confidence')
      filters = { q: 'Alegro', confidence: 'reference', kind: 'missing' }
      get admin_song_reconciliations_path(filters)
      assert_select 'article', count: 1
      assert_select 'article [data-confidence=reference]', text: /末尾/
      get new_admin_song_reconciliation_path(filters.merge(@ids).merge(dam_id: source.id))
      assert_select 'a[href=?]', admin_song_reconciliations_path(filters), text: '保留して戻る'
    end

    test 'reference matches require explicit confirmation even if a different filter is submitted' do
      @dam.update!(title: 'Help me,ERINNNNNN!!')
      @joy.update!(title: 'Help me，ERINNNNNN!! ～たすけてえーりん!!～')
      preview
      assert_select '[data-confidence=reference]', text: /副題/
      assert_select 'input[name=same_song][required]'
      token = form_token
      post admin_song_reconciliations_path(@ids.merge(confidence: 'high')), params: { token:, confirm: '1' }
      assert_response :unprocessable_content
      assert_empty @joy.reload.original_songs
      post admin_song_reconciliations_path(@ids), params: { token:, confirm: '1', same_song: '1' }
      assert_response :redirect
      assert_equal @dam.original_song_ids.sort, @joy.reload.original_song_ids.sort
    end

    test 'preview is read only and copies all six URLs and multiple originals once' do
      assert_no_difference 'ChangeLog.count' do
        comparison = open_pair
        columns = css_select('input[name="columns[]"][checked]').pluck('value')
        assert_equal URLS.keys.map(&:to_s).sort, columns.sort
        codes = css_select('input[name="codes[]"][checked]').pluck('value')
        post preview_admin_song_reconciliations_path(@ids), params: { token: comparison, mode: 'copy', codes:, columns: }
        assert_response :success
        assert_select '[data-reconciliation-change]', text: /原曲 0曲 → 2曲 ・ URL 6件追加/
        assert_select 'input[name=same_song]', count: 0
        assert_confirmation_prompt 'form', '確認した内容を配信曲に反映しますか？'
      end
      assert_empty @joy.reload.original_songs
      token = form_token
      assert_difference 'ChangeLog.count', 1 do
        apply(token)
        assert_redirected_to admin_song_reconciliations_path
        apply(token)
        assert_response :conflict
      end
      assert_equal URLS.stringify_keys, @joy.reload.attributes.slice(*URLS.keys.map(&:to_s))
      assert_equal @dam.original_song_ids.sort, @joy.original_song_ids.sort
      log = ChangeLog.find_by!(record_id: @joy.id)
      assert_includes log.changed_fields['reconciliation']['after'], @dam.id
      assert_equal URLS[:youtube_url], log.changed_fields['youtube_url']['after']
    end

    test 'copying original links alone refreshes the export timestamp and preserves existing URLs' do
      @joy.update!(spotify_url: 'https://example.org/keep', updated_at: 2.months.ago)
      preview(codes: [@second.code])
      apply(form_token)
      assert_response :redirect
      assert_equal [@second.code], @joy.reload.original_song_ids
      assert_operator @joy.updated_at, :>, 1.month.ago
      assert_equal 'https://example.org/keep', @joy.spotify_url
      assert_empty @joy.youtube_url
    end

    test 'copies from JOYSOUND to DAM and refuses protected or unrelated fields' do
      @joy.original_songs << @first
      @dam.original_songs.clear
      @joy.update!(youtube_url: URLS[:youtube_url], spotify_url: 'https://example.org/not-spotify')
      @dam.update!(youtube_url: '')
      open_pair
      assert_equal ['youtube_url'], css_select('input[name="columns[]"][checked]').pluck('value')
      preview(codes: [@first.code], columns: ['youtube_url'])
      apply(form_token)
      assert_response :redirect
      assert_equal [@first.code], @dam.reload.original_song_ids
      assert_equal URLS[:youtube_url], @dam.youtube_url
      assert_equal URLS[:spotify_url], @dam.spotify_url
    end

    [{ columns: ['url'] }, { columns: ['youtube_url'] }, { columns: ['spotify_url'] }, { codes: ['nonexistent'] },
     { codes: [] }, { codes: { bogus: 'code' } }, { mode: 'custom' }].each do |invalid|
      test "rejects invalid copy selection #{invalid.inspect}" do
        @joy.update!(youtube_url: 'https://example.org/keep')
        @dam.update!(spotify_url: 'https://example.org/invalid')
        comparison = open_pair
        post preview_admin_song_reconciliations_path(@ids), params: { token: comparison, mode: 'copy', codes: [@first.code] }.merge(invalid)
        assert_response :unprocessable_content
        assert_empty @joy.reload.original_songs
      end
    end

    test 'unifying requires an explicit removal check and changes only the selected side' do
      replaced = create_original_song(title: '外れる原曲')
      @joy.original_songs = [@first, replaced]
      get admin_song_reconciliations_path(kind: 'different')
      assert_select 'article', text: /外れる原曲/
      assert_select 'article a[href=?]', new_admin_song_reconciliation_path(@ids.merge(kind: 'different')), text: 'この組の統一方法を選ぶ'
      preview(mode: 'dam')
      assert_select '[data-reconciliation-change]', count: 1
      assert_select 'input[name="remove"][required]'
      token = form_token
      apply(token)
      assert_response :unprocessable_content
      assert_includes @joy.reload.original_song_ids, replaced.code
      apply(token, remove: '1')
      assert_response :redirect
      assert_equal @dam.original_song_ids.sort, @joy.reload.original_song_ids.sort
      assert_empty @joy.youtube_url
      assert_equal [@joy.id], ChangeLog.where(resource_key: 'song').pluck(:record_id)
    end

    test 'manual selection can add an original absent from both and remove a common one' do
      @joy.original_songs << @first
      extra = create_original_song(title: '新しい原曲')
      preview(mode: 'custom', codes: [extra.code])
      assert_select '[data-reconciliation-change]', count: 2
      apply(form_token, remove: '1')
      assert_response :redirect
      assert_equal [extra.code], @dam.reload.original_song_ids
      assert_equal [extra.code], @joy.reload.original_song_ids
      assert_equal 2, ChangeLog.where(resource_key: 'song').count
    end

    test 'rolls back both changes and the first history entry if the second history fails' do
      @joy.original_songs << @first
      extra = create_original_song
      preview(mode: 'custom', codes: [extra.code])
      saved = ChangeLog.method(:record_update!)
      second_id = @joy.id
      write = lambda do |**attributes|
        raise ActiveRecord::RecordNotSaved if attributes.fetch(:record).id == second_id

        saved.call(**attributes)
      end
      assert_no_difference 'ChangeLog.count' do
        with_singleton_method(ChangeLog, :record_update!, write) { apply(form_token, remove: '1') }
        assert_response :unprocessable_content
      end
      assert_equal [@first.code, @second.code].sort, @dam.reload.original_song_ids.sort
      assert_equal [@first.code], @joy.reload.original_song_ids
      assert_operator @joy.updated_at, :<, 1.month.ago
    end

    test 'a newly filled URL and original links changed after preview are protected' do
      preview(columns: ['youtube_url'])
      @joy.update!(youtube_url: 'https://example.org/new')
      apply(form_token)
      assert_response :conflict
      assert_equal 'https://example.org/new', @joy.reload.youtube_url
      preview
      @joy.original_songs << @second
      apply(form_token)
      assert_response :conflict
      assert_equal [@second.code], @joy.reload.original_song_ids
    end

    test 'originals reserved for manual review cannot be adopted' do
      @dam.original_songs << create_original_song(title: 'その他')
      get new_admin_song_reconciliation_path(@ids)
      assert_select 'input[name="token"]', 0
      assert_select '.alert-warning', text: /手動/
    end

    test 'rejects a missing, comparison-only, altered, expired or cross-session confirmation' do
      apply('')
      assert_response :conflict
      apply(open_pair)
      assert_response :conflict
      preview
      token = form_token
      apply("#{token}x")
      assert_response :conflict
      travel 16.minutes do
        apply(token)
        assert_response :conflict
      end
      reset!
      apply(token)
      assert_response :conflict
      assert_empty @joy.reload.original_songs
    end

    test 'refuses a confirmed selection for another matching song or without confirmation' do
      other = create_song(display_artist: @joy.display_artist, title: @joy.title)
      preview
      token = form_token
      post admin_song_reconciliations_path(@ids.merge(joy_id: other.id)), params: { token:, confirm: '1' }
      assert_response :conflict
      post admin_song_reconciliations_path(@ids), params: { token: }
      assert_response :unprocessable_content
      assert_empty SongsOriginalSong.where(song_id: [@joy.id, other.id])
    end

    test 'rechecks permission on both songs before changing either' do
      @joy.original_songs << @first
      extra = create_original_song
      preview(mode: 'custom', codes: [extra.code])
      factory = SongPolicy.method(:new)
      forbidden_id = @joy.id
      restricted = lambda do |user, song|
        policy = factory.call(user, song)
        policy.define_singleton_method(:update?) { false } if song.id == forbidden_id
        policy
      end
      assert_no_difference 'ChangeLog.count' do
        with_singleton_method(SongPolicy, :new, restricted) { apply(form_token, remove: '1') }
        assert_redirected_to admin_root_path
      end
      assert_equal [@first.code, @second.code].sort, @dam.reload.original_song_ids.sort
      assert_equal [@first.code], @joy.reload.original_song_ids
    end

    test 'detects a renamed original added manually after comparison' do
      @joy.original_songs << @first
      extra = create_original_song
      preview(mode: 'custom', codes: [extra.code])
      extra.update!(title: '確認後に変更')
      apply(form_token, remove: '1')
      assert_response :conflict
      assert_empty extra.songs
    end

    test 'detects changes in joins and source URLs before saving' do
      comparison = open_pair
      @dam.original_songs = [@first]
      post preview_admin_song_reconciliations_path(@ids), params: { token: comparison, mode: 'copy', codes: [@first.code] }
      assert_response :conflict
      preview(codes: [@first.code])
      @dam.update!(youtube_url: '')
      apply(form_token)
      assert_response :conflict
      preview(codes: [@first.code])
      @joy.display_artist.circles.clear
      apply(form_token)
      assert_response :conflict
      assert_empty @joy.reload.original_songs
    end

    private

    def open_pair
      get new_admin_song_reconciliation_path(@ids)
      assert_response :success
      form_token
    end

    def form_token
      css_select('input[name="token"]').first['value']
    end

    def preview(mode: 'copy', codes: [@first.code, @second.code], columns: [])
      token = open_pair
      post preview_admin_song_reconciliations_path(@ids), params: { token:, mode:, codes:, columns: }.compact_blank
      assert_response :success
    end

    def apply(token, remove: nil)
      post admin_song_reconciliations_path(@ids), params: { token:, confirm: '1', remove: }
    end
  end
end

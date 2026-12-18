require 'test_helper'

module Admin
  class SongReconciliationBatchesControllerTest < ActionDispatch::IntegrationTest
    VIDEO = 'https://www.youtube.com/watch?v=D1HAsA0_tBQ'.freeze

    setup do
      @circle = Circle.create!(name: '一括テスト')
      @dam, @joy = %w[DAM JOYSOUND].map do |type|
        create_display_artist(karaoke_type: type).tap { |artist| artist.circles << @circle }
      end
      @first = create_original_song(title: '最初の原曲')
      @second = create_original_song(title: '別の原曲')
      @a = create_song(title: 'First', display_artist: @dam, youtube_url: VIDEO)
      @b = create_song(title: 'First', display_artist: @joy)
      @c = create_song(title: 'Second', display_artist: @joy, youtube_url: VIDEO)
      @d = create_song(title: 'Second', display_artist: @dam, youtube_url: 'https://example.org/keep')
      @a.original_songs = [@first, @second]
      @c.original_songs << @second
    end

    test 'URL only batch defaults to available URLs and respects row adjustments and protected destinations' do
      @b.original_songs = [@first, @second]
      @d.original_songs = [@second]
      @a.update!(nicovideo_url: 'https://www.nicovideo.jp/watch/sm44101394')
      @d.update!(nicovideo_url: 'https://www.nicovideo.jp/watch/sm44101394')
      list('urls')
      preview
      assert_response :success
      assert_select 'p', text: /URL3件追加/
      assert_select '[data-batch-row] p .badge', text: 'URLを追加', count: 2
      assert_select '[data-batch-row] p .badge', text: '変更なし', count: 2
      assert_select 'p + a[href=?]', admin_song_path(@b), text: @b.title
      assert_select 'input[name$="[codes][]"]', count: 0
      key = @keys.first
      preview(token: token, revision: '1', rows: { key => { mode: 'urls', columns: ['youtube_url'] } })
      assert_response :success
      assert_select 'p', text: /URL2件追加/
      apply(token)
      assert_response :redirect
      assert_equal VIDEO, @b.reload.youtube_url
      assert_empty @b.nicovideo_url
      assert_equal @d.nicovideo_url, @c.reload.nicovideo_url
      assert_equal 'https://example.org/keep', @d.reload.youtube_url
      assert_equal @a.original_song_ids.sort, @b.original_song_ids.sort
    end

    test 'an unedited URL batch saves all services on the same destination in both directions' do
      @b.original_songs = @a.original_songs.to_a
      @d.original_songs << @second
      @d.update!(youtube_url: '')
      music = {
        apple_music_url: 'https://music.apple.com/jp/album/name/1438499549?i=1438499550',
        youtube_music_url: 'https://music.youtube.com/watch?v=Ep7RPVcQVxY',
        spotify_url: 'https://open.spotify.com/track/1pG5tdUY3ohex2yLvGn6hn',
        line_music_url: 'https://music.line.me/webapp/track/mt00000000142e7339'
      }
      @a.update!(**music, youtube_url: '')
      @c.update!(music)
      list('urls')
      preview
      assert_response :success
      assert_select 'p', text: /URL9件追加/
      apply(token)
      assert_response :redirect
      assert_equal music.stringify_keys, @b.reload.slice(*music.keys)
      assert_equal music.merge(youtube_url: VIDEO).stringify_keys, @d.reload.slice(*music.keys, :youtube_url)
    end

    test 'ambiguous URL candidates stay individual even when a filter hides the other pair' do
      @b.original_songs = [@first, @second]
      @b.update!(song_number: '1324567')
      extra = create_song(title: 'First', display_artist: @joy)
      extra.original_songs = [@first, @second]
      get admin_song_reconciliations_path(kind: 'urls', q: '1324567')
      assert_select 'article', count: 1
      assert_select 'input[data-batch-item]', count: 0
      assert_select 'a', text: 'コピーするURLを選ぶ'
    end

    test 'each direction offers an individual link independent of the unchecked batch selection' do
      list
      assert_select 'label', text: /このページの2曲を全選択/
      [[@a, @b, 'DAM → JOYSOUND'], [@d, @c, 'JOYSOUND → DAM']].each do |dam, joy, direction|
        path = new_admin_song_reconciliation_path(kind: 'missing', q: '一括テスト', dam_id: dam.id, joy_id: joy.id)
        assert_select 'article', text: /#{direction}/, count: 1 do
          assert_select 'label', text: /一括選択/ do
            assert_select 'input[type=checkbox]:not([checked])'
          end
          assert_select 'a[href=?]', path, text: 'この曲の補完内容を選ぶ'
        end
      end
    end

    test 'selecting the entire page still requires confirmation for each reference before any copy' do
      @b.update!(title: 'First?')
      list
      assert_select 'input[data-batch-item="reference"]', count: 1
      assert_select 'label', text: /このページの2曲を全選択/
      preview
      assert_select 'input[name="same_song[]"][required]:not([checked])', count: 1
      confirmation = token
      assert_no_difference 'ChangeLog.count' do
        apply(confirmation)
        assert_response :unprocessable_content
      end
      assert_empty @b.reload.original_song_ids
      assert_empty @d.reload.original_song_ids
      apply(confirmation, same_song: [@keys.first])
      assert_response :redirect
      assert_equal @a.original_song_ids.sort, @b.reload.original_song_ids.sort
      assert_equal @c.original_song_ids, @d.reload.original_song_ids
    end

    test 'one preview covers both directions and writes exactly the selected fields once' do
      list
      columns = css_select('input[name="columns[]"][checked]').pluck('value')
      assert_equal Song::SERVICE_URL_COLUMNS.map(&:to_s).sort, columns.sort
      assert_select 'input[data-batch-item][data-batch-urls="youtube_url"]', count: 1
      assert_select 'input[data-batch-item][data-batch-urls=""]', count: 1
      assert_no_difference 'ChangeLog.count' do
        preview(columns:)
        assert_response :success
        assert_select '[data-batch-row]', count: 2
        assert_select '[data-batch-row] p .badge', text: 'コピー元', count: 2
        assert_select '[data-batch-row] p .badge', text: 'コピー先', count: 2
        assert_select 'p', text: /URL1件追加/
        assert_select 'input[name$="[columns][]"][checked][value=youtube_url]', count: 1
        assert_confirmation_prompt 'form#batch-apply', '確認した2曲に反映しますか？'
        assert_select 'p', text: /設定済みのため維持/
        assert_select 'input[name="same_song[]"]', count: 0
      end
      assert_empty @b.reload.original_song_ids
      confirmation = token
      assert_difference 'ChangeLog.count', 2 do
        apply(confirmation)
        assert_redirected_to admin_song_reconciliations_path(kind: 'missing', q: '一括テスト')
        apply(confirmation)
        assert_response :conflict
      end
      assert_equal @a.original_song_ids.sort, @b.reload.original_song_ids.sort
      assert_equal @c.original_song_ids, @d.reload.original_song_ids
      assert_equal VIDEO, @b.youtube_url
      assert_equal 'https://example.org/keep', @d.youtube_url
      ids = ChangeLog.where(record_id: [@b.id, @d.id]).map { |log| log.changed_fields['reconciliation']['after'].split.last }
      assert_equal 1, ids.uniq.size
    end

    test 'clearing all services stays originals only through reselect and save' do
      list
      preview
      assert_select 'p', text: /URL0件追加/
      post reselect_admin_song_reconciliation_batch_path, params: { token: token }
      assert_response :success
      assert_select 'input[name="columns[]"][checked]', count: 0
      preview(token: token, selected: css_select('input[data-batch-item][checked]').pluck('value'))
      apply(token)
      assert_response :redirect
      assert_equal @a.original_song_ids.sort, @b.reload.original_song_ids.sort
      assert_empty @b.youtube_url
    end

    test 'inline review keeps adjusted fields while adding another song and needs a new confirmation' do
      list
      key = @keys.first
      selection = { token: @token, selected: @keys, columns: ['youtube_url'], rows: { key => { mode: 'copy', codes: [@second.code] } } }
      post preview_admin_song_reconciliation_batch_path, params: selection, headers: { 'X-Reconciliation-Preview' => '1' }
      assert_response :success
      assert_select '#admin-main, #batch-reselect', count: 0
      assert_select '[data-batch-review] [data-batch-row]', count: 2
      assert_select '[data-batch-review] [data-action="reconciliation-batch#reselect"]'
      assert_select '#batch-apply input[name=token]'
      assert_select 'p', text: /URL0件追加/
      assert_empty @b.reload.original_songs
      apply(token)
      assert_response :redirect
      assert_equal [@second.code], @b.reload.original_song_ids
      assert_empty @b.youtube_url
      assert_equal [@second.code], @d.reload.original_song_ids
    end

    test 'listing adjustments cannot include unrelated originals or overwrite existing URLs' do
      list
      other = create_original_song(title: '対象外')
      preview(rows: { @keys.first => { mode: 'copy', codes: [other.code] } })
      assert_response :unprocessable_content
      preview(rows: { @keys.last => { mode: 'copy', codes: [@second.code], columns: ['youtube_url'] } })
      assert_response :unprocessable_content
      assert_equal 'https://example.org/keep', @d.reload.youtube_url
      assert_empty @b.reload.original_songs
    end

    test 'rechecks edited originals, explicit empty URL selection and exclusions' do
      list
      preview(columns: ['youtube_url'])
      key = @keys.first
      preview(token: token, revision: '1', selected: [key], rows: { key => { mode: 'copy', codes: [@second.code] } })
      assert_response :success
      assert_select '[data-batch-row]', count: 1
      apply(token)
      assert_response :redirect
      assert_equal [@second.code], @b.reload.original_song_ids
      assert_empty @b.youtube_url
      assert_empty @d.reload.original_song_ids
    end

    test 'a changed destination aborts all writes and the remaining signed selection can be previewed again' do
      list
      preview(columns: ['youtube_url'])
      confirmation = token
      @d.update!(spotify_url: 'https://example.org/new')
      assert_no_difference 'ChangeLog.count' do
        apply(confirmation)
        assert_response :conflict
        assert_includes flash[:alert], '1組に再確認が必要です'
        assert_select '[data-batch-failure] p', text: /Second.*登録内容が一覧表示後に変わりました/
        assert_select 'input[name="selected[]"][value=?]', @keys.first
        assert_empty @b.reload.original_song_ids
        recovery = token
        apply(recovery)
        assert_response :conflict
        preview(token: recovery, recover: '1', selected: [@keys.first])
        assert_response :success
      end
      apply(token)
      assert_response :redirect
      assert_equal VIDEO, @b.reload.youtube_url
      assert_empty @d.reload.original_song_ids
    end

    test 'a source hidden by a filter or added after selection cannot be bulk copied' do
      list
      extra = create_song(title: 'First《本人映像》', display_artist: @joy)
      extra.original_songs << @first
      other = create_song(title: 'First', display_artist: @dam)
      other.original_songs << @second
      preview
      assert_response :conflict
      get admin_song_reconciliations_path(song_id: @a.id, kind: 'missing')
      assert_select 'input[data-batch-item]', count: 0
      assert_select 'a', text: 'コピー元が2件・候補を比較'
      assert_select 'article a', text: 'この曲の補完内容を選ぶ'
    end

    [[], ['bogus'], %w[0 0], Array.new(51, &:to_s)].each do |selected|
      test "rejects invalid selected keys #{selected.first(2)} size #{selected.size}" do
        list
        preview(selected:)
        assert_response :unprocessable_content
      end
    end

    test 'checks purposes, columns, expiry and replay in another session' do
      list
      preview(columns: ['url'])
      assert_response :unprocessable_content
      apply(@token)
      assert_response :conflict
      preview
      confirmation = token
      apply("#{confirmation}x")
      assert_response :conflict
      travel 16.minutes do
        apply(confirmation)
        assert_response :conflict
        assert_includes flash[:alert], '確認の有効期限（15分）'
      end
      reset!
      apply(confirmation)
      assert_response :conflict
      assert_empty @b.reload.original_song_ids
    end

    test 'fills an entire page from a shared read-only source with one preview' do
      49.times { create_song(title: 'First', display_artist: @joy) }
      get admin_song_reconciliations_path(q: 'First')
      assert_response :success
      keys = css_select('[data-batch-item]').pluck('value')
      assert_equal 50, keys.size
      ticket = token
      single = capture_sql_statements { preview(token: ticket, selected: keys.take(1), columns: Song::SERVICE_URL_COLUMNS) }
      assert_response :success
      full = capture_sql_statements { preview(token: ticket, selected: keys, columns: Song::SERVICE_URL_COLUMNS) }
      assert_response :success
      assert_operator full.size, :<=, single.size + 1
      assert_select '[data-batch-row]', count: 50
      assert_difference 'ChangeLog.count', 50 do
        apply(token)
        assert_response :redirect
      end
      assert_equal 50, Song.where(title: 'First', display_artist: @joy, youtube_url: VIDEO).with_original_songs.count
    end

    test 'custom unification, opposite side selection and per-row confirmations' do
      @b.update!(title: 'First?')
      @b.original_songs << @first
      @d.original_songs << @first
      extra = create_original_song(title: '追加原曲')
      list('different')
      first, second = @keys
      preview(rows: { first => { mode: 'custom', codes: [extra.code] }, second => { mode: 'joy' } })
      assert_response :success
      assert_select 'input[name="same_song[]"][required]', count: 1
      assert_select 'input[name="remove[]"][required]', count: 2
      assert_select '[data-batch-row] p .badge', text: '原曲を変更', count: 3
      assert_select '[data-batch-row] p .badge', text: '変更なし', count: 1
      confirmation = token
      apply(confirmation, remove: @keys)
      assert_response :unprocessable_content
      apply(confirmation, same_song: [first], remove: [second])
      assert_response :unprocessable_content
      assert_difference 'ChangeLog.count', 3 do
        apply(confirmation, same_song: [first], remove: @keys)
        assert_response :redirect
      end
      assert_equal [extra.code], @a.reload.original_song_ids
      assert_equal [extra.code], @b.reload.original_song_ids
      assert_equal [@second.code], @d.reload.original_song_ids
      assert_equal 'https://example.org/keep', @d.youtube_url
    end

    test 'reselect restores choices only for unchanged rows' do
      list
      preview(columns: ['youtube_url'])
      @d.update!(title: '変更済み')
      post reselect_admin_song_reconciliation_batch_path, params: { token: token }
      assert_response :success
      assert_select 'input[data-batch-item][checked]', count: 1
      assert_select 'input[name="columns[]"][checked]', count: 1
      assert_select 'input[name="columns[]"][checked][value=youtube_url]'
    end

    test 'if any destination loses permission after preview no other destination is saved' do
      list
      preview
      factory = SongPolicy.method(:new)
      forbidden_id = @d.id
      restricted = lambda do |user, song|
        policy = factory.call(user, song)
        policy.define_singleton_method(:update?) { false } if song.is_a?(Song) && song.id == forbidden_id
        policy
      end
      assert_no_difference 'ChangeLog.count' do
        with_singleton_method(SongPolicy, :new, restricted) { apply(token) }
        assert_redirected_to admin_root_path
      end
      assert_empty @b.reload.original_song_ids
    end

    test 'a revision cannot add rows or overwrite a protected URL' do
      list
      key = @keys.last
      preview(selected: [key])
      previous = token
      preview(token: previous, revision: '1')
      assert_response :unprocessable_content
      preview(token: previous, selected: [key], revision: '1', rows: { key => { mode: 'copy', codes: [@second.code], columns: ['youtube_url'] } })
      assert_response :unprocessable_content
      assert_equal 'https://example.org/keep', @d.reload.youtube_url
    end

    test 'an unsupported action never falls back to either side' do
      @b.original_songs << @first
      @d.original_songs << @first
      list('different')
      preview(rows: @keys.index_with { { mode: 'unknown' } })
      assert_response :unprocessable_content
      assert_empty ChangeLog.where(record_id: [@b.id, @d.id])
    end

    test 'overlapping unifications are rejected even when both would choose the same side' do
      @b.original_songs << @first
      extra = create_song(title: 'First', display_artist: @joy)
      extra.original_songs << @second
      get admin_song_reconciliations_path(q: '一括テスト', kind: 'different')
      keys = css_select('[data-batch-item]').pluck('value')
      assert_equal 2, keys.size
      preview(token: token, selected: keys, rows: keys.index_with { { mode: 'dam' } })
      assert_response :unprocessable_content
    end

    test 'failure in the last history entry rolls back prior songs and URLs' do
      list
      preview(columns: ['youtube_url'])
      saved = ChangeLog.method(:record_update!)
      count = 0
      write = lambda do |**attributes|
        count += 1
        raise ActiveRecord::RecordNotSaved if count == 2

        saved.call(**attributes)
      end
      assert_no_difference 'ChangeLog.count' do
        with_singleton_method(ChangeLog, :record_update!, write) { apply(token) }
        assert_response :unprocessable_content
      end
      assert_equal 2, count
      assert_empty @b.reload.original_song_ids
      assert_empty @b.youtube_url
      assert_empty @d.reload.original_song_ids
    end

    private

    def list(kind = 'missing')
      get admin_song_reconciliations_path(q: '一括テスト', kind:)
      assert_response :success
      @token = token
      @keys = [@a, @d].map { |song| css_select("input[data-ids^='#{song.id} ']").first['value'] }
    end

    def token
      css_select('input[name="token"]').first['value']
    end

    def preview(**options)
      post preview_admin_song_reconciliation_batch_path, params: { token: @token, selected: @keys }.merge(options)
    end

    def apply(confirmation, **options)
      post admin_song_reconciliation_batch_path, params: { token: confirmation, confirm: '1' }.merge(options)
    end
  end
end

require 'test_helper'

module Admin
  class SongReconciliationExclusionsControllerTest < ActionDispatch::IntegrationTest
    setup do
      circle = Circle.create!(name: '除外用サークル')
      @dam = create_song(title: '対象曲')
      @joy = create_song(title: '対象曲', display_artist: create_display_artist(karaoke_type: 'JOYSOUND'))
      [@dam, @joy].each { |song| song.display_artist.circles << circle }
      @dam.original_songs << create_original_song
      @ids = { dam_id: @dam.id, joy_id: @joy.id }
    end

    test 'excludes only the selected pair and allows restoring it even after a title changes' do
      token = exclusion_token
      extra = create_song(title: '対象曲《本人映像》', display_artist: @joy.display_artist)
      assert_difference 'SongReconciliationExclusion.count', 1 do
        post admin_song_reconciliation_exclusions_path, params: { token: }
      end
      assert_redirected_to admin_song_reconciliations_path(q: '除外用サークル', kind: 'missing')
      query = SongReconciliationQuery.new(Song.all)
      assert_nil query.find(*@ids.values)
      assert_equal extra.id, query.for_songs([@dam]).sole.joy.song.id
      assert_empty @joy.reload.original_song_ids
      @joy.update!(title: '題名変更')
      get admin_song_reconciliation_exclusions_path
      assert_select 'article', text: /題名変更/
      exclusion = SongReconciliationExclusion.find_by!(@ids)
      assert_select 'form[action=?]', admin_song_reconciliation_exclusion_path(exclusion, page: 1)
      assert_difference 'SongReconciliationExclusion.count', -1 do
        delete admin_song_reconciliation_exclusion_path(exclusion)
      end
      @joy.update!(title: '対象曲')
      assert query.find(*@ids.values)
    end

    test 'a previously previewed pair cannot be saved after exclusion' do
      token = exclusion_token
      listing = css_select('input[name=token]').first['value']
      key = css_select('[data-batch-item]').first['value']
      post preview_admin_song_reconciliation_batch_path, params: { token: listing, selected: [key] }
      assert_response :success
      confirmation = css_select('input[name=token]').first['value']
      post admin_song_reconciliation_exclusions_path, params: { token: }
      post admin_song_reconciliation_batch_path, params: { token: confirmation, confirm: '1' }
      assert_response :conflict
      assert_empty @joy.reload.original_song_ids
    end

    test 'a song edited while rendering the list cannot be excluded or previewed with an outdated card' do
      query = SongReconciliationQuery.new(Song.all)
      read_pairs = query.method(:pairs)
      dam = @dam
      query.define_singleton_method(:pairs) do
        read_pairs.call.tap { dam.update!(song_number: '111-22') }
      end
      exclusion = with_singleton_method(SongReconciliationQuery, :new, ->(_scope) { query }) { exclusion_token }
      listing = css_select('input[name=token]').first['value']
      key = css_select('[data-batch-item]').first['value']
      post preview_admin_song_reconciliation_batch_path, params: { token: listing, selected: [key] }
      assert_response :conflict
      assert_no_difference 'SongReconciliationExclusion.count' do
        post admin_song_reconciliation_exclusions_path, params: { token: exclusion }
      end
    end

    test 'rejects tampering and stale evidence' do
      token = exclusion_token
      assert_no_difference 'SongReconciliationExclusion.count' do
        post admin_song_reconciliation_exclusions_path, params: { token: "#{token}a" }
        assert_redirected_to admin_song_reconciliations_path
        @dam.update!(song_number: '111-22')
        post admin_song_reconciliation_exclusions_path, params: { token: }
        assert_redirected_to admin_song_reconciliations_path
      end
    end

    private

    def exclusion_token
      get admin_song_reconciliations_path(q: '除外用サークル')
      assert_response :success
      css_select('button[form=exclude-pair]').first['value']
    end
  end
end

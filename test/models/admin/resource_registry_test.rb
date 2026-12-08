require 'test_helper'

module Admin
  class ResourceRegistryTest < ActiveSupport::TestCase
    test 'fetches every configured resource by key' do
      expected_keys = %i[
        original original_song karaoke_delivery_model circle song display_artist
        dam_song dam_artist_url joysound_song joysound_music_post
      ]

      assert_equal expected_keys, ResourceRegistry.all.keys
      expected_keys.each do |key|
        assert_equal key, ResourceRegistry.fetch(key).key
      end
    end

    test 'derives route controller and parameter names from resource key' do
      resource = ResourceRegistry.fetch(:karaoke_delivery_model)

      assert_equal 'karaoke_delivery_models', resource.controller_name
      assert_equal 'karaoke_delivery_models', resource.route_name
      assert_equal :karaoke_delivery_model, resource.param_key
    end

    test 'form fields are the editable fields only' do
      resource = ResourceRegistry.fetch(:song)

      assert(resource.form_fields.none?(&:readonly))
      assert_not_includes resource.form_fields.map(&:name), :title
    end

    # 編集ボタンと編集の見出しは、同じ文言（edit_label）から出す。決めていなければ、ボタンは「編集」
    test 'edit button label comes from the edit label and falls back to a plain edit' do
      assert_equal '外部リンクを編集', ResourceRegistry.fetch(:song).edit_button_label
      assert_nil ResourceRegistry.fetch(:karaoke_delivery_model).edit_label
      assert_equal '編集', ResourceRegistry.fetch(:karaoke_delivery_model).edit_button_label
    end

    test 'finds filters by string or symbol name' do
      resource = ResourceRegistry.fetch(:song)

      assert_equal resource.filter_by_name(:karaoke_type), resource.filter_by_name('karaoke_type')
      assert_nil resource.filter_by_name(:missing)
    end

    test 'configured resources expose required attributes' do
      ResourceRegistry.all.each do |key, resource|
        assert_equal key, resource.key
        assert resource.model < ApplicationRecord, "#{key} must reference an application model"
        assert_predicate resource.label, :present?, "#{key} must define a label"
        assert_includes [String, Symbol, Proc], resource.title.class, "#{key} must define a display title"
        assert_predicate resource.fields, :present?, "#{key} must define fields"
      end
    end

    test 'configured resource fields filters and operations have unique keys' do
      ResourceRegistry.all.each_value do |resource|
        assert_unique_names(resource.fields, "#{resource.key} fields")
        assert_unique_names(resource.filters, "#{resource.key} filters")
        assert_unique_names(resource.operations, "#{resource.key} operations", attribute: :key)
        assert_unique_names(resource.operations, "#{resource.key} operation action keys", attribute: :action_key)
      end
    end

    test 'configured operations expose labels groups descriptions and executable targets' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.each do |operation|
          assert_predicate operation.label, :present?, "#{resource.key}.#{operation.key} must define a label"
          assert_predicate operation.group, :present?, "#{resource.key}.#{operation.key} must define a group"
          assert_predicate operation.description, :present?, "#{resource.key}.#{operation.key} must define a description"

          target_count = [operation.handler, operation.method_name].count(&:present?)
          assert_equal 1, target_count, "#{resource.key}.#{operation.key} must define exactly one handler or method_name"
        end
      end
    end

    test 'configured includes reference model associations' do
      ResourceRegistry.all.each_value do |resource|
        assert_valid_includes(resource.model, resource.includes, resource.key)
      end
    end

    test 'configured search columns resolve to model or association columns' do
      ResourceRegistry.all.each_value do |resource|
        resource.search.each do |entry|
          next assert_includes(resource.model.column_names, entry.to_s, "#{resource.key} search #{entry}") unless entry.is_a?(Hash)

          entry.each do |association_name, columns|
            association = resource.model.reflect_on_association(association_name)
            assert association, "#{resource.key} search #{association_name} must reference an association"
            Array(columns).each do |column|
              assert_includes association.klass.column_names, column.to_s, "#{resource.key} search #{association_name}.#{column}"
            end
          end
        end
      end
    end

    # 受け取る値は編集できる項目から作るので（Resource#strong_parameters）、編集できる項目はモデルの列でなければならない
    # （列でない名前を受け取ると保存で落ちる）
    test 'editable fields are model columns' do
      ResourceRegistry.all.each_value do |resource|
        resource.form_fields.each do |field|
          assert_includes resource.model.column_names, field.name.to_s, "#{resource.key}.#{field.name}"
        end
      end
    end

    test 'readonly fields do not carry input types or options' do
      builder = Class.new { include ResourceRegistryBuilder }.new

      assert_raises(ArgumentError) { builder.send(:field, :url, label: 'URL', type: :url, readonly: true) }
      assert_equal :text, builder.send(:field, :url, label: 'URL', readonly: true).type
    end

    test 'strong parameters and other unknown keys cannot be given to a resource' do
      builder = Class.new { include ResourceRegistryBuilder }.new

      assert_raises(ArgumentError) do
        builder.send(:resource, key: :song, model: Song, label: '配信曲', title: :title, fields: [], strong_parameters: %i[title], list: nil)
      end
      assert_raises(ArgumentError) do
        builder.send(:resource, key: :song, model: Song, label: '配信曲', title: :title, fields: [], list: nil, serach: [])
      end
    end

    test 'async operations do not require direct file uploads' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.select(&:async).each do |operation|
          assert(operation.inputs.none? { |input| input[:type] == :file }, "#{resource.key}.#{operation.key} cannot be async with file inputs")
        end
      end
    end

    test 'download operations are kept synchronous' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.select { |operation| operation.response == :download }.each do |operation|
          assert_not_predicate operation, :async, "#{resource.key}.#{operation.key} must return downloads in the request"
        end
      end
    end

    test 'builder rejects async operations that need request-bound inputs or responses' do
      builder = Class.new do
        include ResourceRegistryBuilder
      end.new

      assert_raises(ArgumentError) do
        builder.send(:operation, 'TSVインポート', async: true, inputs: [{ name: :tsv_file, type: :file }])
      end

      assert_raises(ArgumentError) do
        builder.send(:operation, 'TSVエクスポート', async: true, response: :download)
      end

      assert_raises(ArgumentError) do
        builder.send(:operation, '一覧の条件で書き出す', async: true, selection: :list)
      end

      assert_raises(ArgumentError) do
        builder.send(:operation, '選んだ対象だけ書き換える', async: true, targets: -> { [] })
      end

      # 旧一覧の選択（:required）はもうない。黙って :none として動かさない
      assert_raises(ArgumentError) do
        builder.send(:operation, '選んだ行だけ書き出す', selection: :required)
      end
    end

    test 'repeatable operations are async and bounded' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.select(&:repeat_while_created).each do |operation|
          assert_predicate operation, :async, "#{resource.key}.#{operation.key} must run async when repeatable"
          assert_operator operation.max_attempts, :>, 1, "#{resource.key}.#{operation.key} must allow multiple attempts"
        end
      end
    end

    test 'async operations define timeout and retry policy metadata' do
      valid_retry_strategies = %i[none repeat_while_created manual]

      ResourceRegistry.all.each_value do |resource|
        resource.operations.select(&:async).each do |operation|
          assert_predicate operation.timeout_seconds, :positive?, "#{resource.key}.#{operation.key} must define timeout_seconds"
          assert_includes valid_retry_strategies, operation.retry_strategy, "#{resource.key}.#{operation.key} must define a known retry strategy"
        end
      end
    end

    # 対象の件数の指標は、同じリソースの件数を数えるものだけ（名前の誤りや、別のものの件数を出さない）
    test 'operation metrics exist and count the same resource' do
      operations = ResourceRegistry.all.values.flat_map { |resource| resource.operations.select(&:metric).map { |operation| [resource, operation] } }

      assert_not_empty operations
      operations.each do |resource, operation|
        assert_equal resource.key, Metrics.fetch(operation.metric).resource_key, "#{resource.key}.#{operation.key}"
      end
    end

    test 'repeatable operations declare repeat retry strategy' do
      ResourceRegistry.all.each_value do |resource|
        resource.operations.select(&:repeat_while_created).each do |operation|
          assert_equal :repeat_while_created, operation.retry_strategy, "#{resource.key}.#{operation.key} must expose repeat retry strategy"
        end
      end
    end

    test 'workflow steps reference configured operations' do
      WorkflowDefinition.all.each_value do |workflow|
        workflow.stages.each do |stage|
          stage.branches.each do |branch|
            branch.steps.each do |step|
              resource = ResourceRegistry.fetch(step.resource_key)

              assert(resource.operations.any? { |operation| operation.key == step.operation_key }, "#{workflow.key} #{step.resource_key}.#{step.operation_key} must reference a configured operation")
            end
          end
        end
      end
    end

    # 一覧の定義の打ち間違いは、画面で押したときではなくここで止める
    test 'every list points at real filters, choices, columns, partials and resources' do
      lookup = ActionView::LookupContext.new(ActionController::Base.view_paths)
      lists = ResourceRegistry.all.values
      assert_not_empty lists

      lists.each do |resource|
        list = resource.list
        where = "#{resource.key}.list"
        assert lookup.exists?("admin/records/details/#{resource.key}", [], true), "#{where}: the detail partial is missing"
        assert lookup.exists?("admin/records/bulk/#{list.bulk}", [], true), "#{where}: bulk #{list.bulk} is missing" if list.bulk

        list.columns.each do |column|
          assert lookup.exists?("admin/records/cells/#{column.cell}", [], true), "#{where}.#{column.key}: cell #{column.cell} is missing" if column.cell
          assert_includes resource.model.column_names, column.sort.to_s, "#{where}.#{column.key}: sort is not a column" if column.sort
        end

        if (segment = list.segment)
          filter = resource.filter_by_name(segment.filter)
          assert filter&.options.present?, "#{where}: segment #{segment.filter} has no choices"
        end

        # チップと「＋条件」の値は、一覧のクエリが受け付ける形でなければならない（受け付けないと押しても何も変わらない）
        conditions = list.chips.map { |chip| [chip.filter, chip.value] } + list.more.flat_map { |name, values| values.map { |value| [name, value] } }
        conditions.each do |name, value|
          query = ResourceIndexQuery.new(resource:, params: ActionController::Parameters.new(filters: { name => value }), scope: resource.model.all,
                                         list:)
          assert_equal({ name.to_s => value.to_s }, query.active_filters, "#{where}: #{name}=#{value} is not a valid condition")
        end
        # セグメントの条件やチップと同じ値を「＋条件」にも置くと、同じ操作が 2 か所に出る（セグメントの条件は外せる条件にも出ない）
        more_pairs = list.more.flat_map { |name, values| values.map { |value| [name.to_s, value.to_s] } }
        assert_empty more_pairs & list.chips.map { |chip| [chip.filter.to_s, chip.value] }, "#{where}: more conditions repeat a chip"
        assert_not_includes list.more.keys.map(&:to_s), list.segment&.filter.to_s, "#{where}: more conditions repeat the segment"
        assert lookup.exists?("admin/records/summaries/#{list.summary}", [], true), "#{where}: summary #{list.summary} is missing" if list.summary
        list.chips.select(&:metric).each do |chip|
          assert_equal resource.key, Metrics.fetch(chip.metric).resource_key, "#{where}: chip #{chip.label} counts another resource"
        end

        assert_predicate resource.search, :present?, "#{where}: a searchable list needs search:" if list.searchable
        list.empty_links.each { |key| assert_predicate ResourceRegistry.fetch(key).search, :present?, "#{where}: empty link #{key} cannot search" }
        list.header_links.each { |link| assert Rails.application.routes.url_helpers.respond_to?(link[:path]), "#{where}: #{link[:path]}" }
        next if list.tabs.empty?

        assert_includes list.tabs, resource.key, "#{where}: tabs must include the list itself"
        list.tabs.each do |key|
          assert_equal list.tabs, ResourceRegistry.fetch(key).list.tabs, "#{where}: tab #{key} must have the same tabs"
        end
      end
    end

    test 'a chip with a metric takes its condition from the metric' do
      builder = Class.new { include ListBuilder }.new

      chip = builder.send(:chip, metric: :original_missing, label: '原曲未紐付け')

      assert_equal [:original_link, 'missing'], [chip.filter, chip.value]
      assert_raises(ArgumentError) { builder.send(:chip, :original_link, :missing, label: '二重', metric: :original_missing) }
    end

    test 'collection and member operations expose stable keys and action keys' do
      song = ResourceRegistry.fetch(:song)
      export = song.operations.find { |operation| operation.key == 'export_songs' }
      dam_song = ResourceRegistry.fetch(:dam_song)
      fetch = dam_song.operations.find { |operation| operation.key == 'fetch_dam_song' }

      assert_equal 'ExportSongs', export.action_key
      assert_equal :collection, export.scope
      assert_equal :list, export.selection
      assert_equal 'FetchDamSong', fetch.action_key
      assert_equal :fetch_dam_song, fetch.handler
      assert(fetch.inputs.any? { |input| input[:name] == :dam_song_url })
    end

    private

    def assert_unique_names(items, label, attribute: :name)
      values = items.map { |item| item.public_send(attribute).to_s }

      assert_equal values.uniq, values, "#{label} must be unique"
    end

    def assert_valid_includes(model, includes, resource_key)
      Array(includes).each do |item|
        case item
        when Hash
          item.each do |association, nested|
            reflection = assert_valid_include(model, association, resource_key)
            assert_valid_includes(reflection.klass, nested, resource_key)
          end
        else
          assert_valid_include(model, item, resource_key)
        end
      end
    end

    def assert_valid_include(model, association, resource_key)
      reflection = model.reflect_on_association(association)

      assert reflection, "#{resource_key} includes #{model.name}.#{association} must reference an association"
      reflection
    end
  end
end

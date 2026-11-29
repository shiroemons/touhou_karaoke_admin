# frozen_string_literal: true

module Admin
  module ResourceFilterDefinitions
    private

    def exact_filter(name, label:, options:)
      filter(name, label:, options:) do |scope, value|
        scope.where(name => value)
      end
    end

    # ID やコードで絞る（アーティストの曲数から配信曲へ、原作から原曲へ など）。選択肢は持たず、値は形だけ確かめる。
    # 外せる条件のチップには lookup で引いた名前を出す（見つからなければ値そのもの）。
    # 自分の列ではなく中間の表で絞るとき（原曲で配信曲を絞る など）は、絞り方をブロックで渡す
    def reference_filter(name, label:, model:, title:, key: :id, &apply)
      apply ||= ->(scope, value) { scope.where(name => value) }
      filter(name, label:, type: :reference, options: {}, lookup: ->(value) { model.find_by(key => value)&.public_send(title) }, &apply)
    end

    def association_exact_filter(name, label:, association:, column:, options:)
      filter(name, label:, options:) do |scope, value|
        reflection = scope.klass.reflect_on_association(association)
        next scope unless reflection

        matching_ids(scope, scope.klass.unscoped.joins(association).where(reflection.klass.table_name => { column => value }))
      end
    end

    # 関連の条件は JOIN して DISTINCT するのではなく、主キーの IN サブクエリにする
    # （一覧の表示用の相関サブクエリが、ページの行だけでなく条件に合う全行で走らないように）
    def matching_ids(scope, matching)
      scope.where(primary_key_in(scope, matching))
    end

    def excluding_ids(scope, matching)
      scope.where.not(primary_key_in(scope, matching))
    end

    def primary_key_in(scope, matching)
      primary_key = scope.klass.arel_table[scope.klass.primary_key]
      primary_key.in(matching.select(primary_key).arel)
    end

    def boolean_filter(name, label:, true_label:, false_label:)
      filter(name, label:, type: :radio, options: { true_value: true_label, false_value: false_label }) do |scope, value|
        case value
        when 'true_value'
          scope.where(name => true)
        when 'false_value'
          scope.where(name => false)
        else
          scope
        end
      end
    end

    def presence_filter(name, label:, present_label:, blank_label:)
      filter(name, label:, type: :radio, options: { present: present_label, blank: blank_label }) do |scope, value|
        case value
        when 'present'
          scope.where.not(name => '')
        when 'blank'
          scope.where(name => '')
        else
          scope
        end
      end
    end

    def association_presence_filter(name, label:, association:)
      filter(name, label:, type: :radio, options: { present: "#{label}あり", blank: "#{label}なし" }) do |scope, value|
        case value
        when 'present'
          matching_ids(scope, scope.klass.unscoped.joins(association))
        when 'blank'
          # where.missing は through の関連で外部結合を重ねるので、途中の 1 件でも欠けると拾い、行も重なる
          # （曲のあるサークルでも、曲のないアーティストがいれば「曲なし」に入る）。present と同じく ID で除く
          excluding_ids(scope, scope.klass.unscoped.joins(association))
        else
          scope
        end
      end
    end

    def date_status_filter(name, label:)
      # 期限切れ→期限が近い順に並べ、まとめての「期限内すべて」は最後に置く
      options = DeliveryDeadlineWindows::WINDOWS.to_h { |window| [window.key.to_sym, window.label] }.merge(active: DeliveryDeadlineWindows::ACTIVE_LABEL)

      filter(name, label:, type: :radio, options:) do |scope, value|
        today = DeliveryDeadlineWindows.current_date
        window = DeliveryDeadlineWindows.fetch(value)

        if value == 'active'
          scope.where(name => today..)
        elsif window
          scope.where(name => window.range(today))
        else
          scope
        end
      end
    end

    def apply_presence_group_filters(scope, values, columns)
      values.reduce(scope) do |filtered_scope, (key, state)|
        column = columns[key.to_sym]
        next filtered_scope unless column

        case state
        when 'present'
          filtered_scope.where.not(column => '')
        when 'missing'
          filtered_scope.where(column => '')
        else
          filtered_scope
        end
      end
    end
  end
end

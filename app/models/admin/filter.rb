# frozen_string_literal: true

module Admin
  # type: :reference は選択肢を持たず、ID やコードで絞る（値は形だけ確かめ、ラベルは lookup で引く）
  Filter = Data.define(:name, :label, :type, :options, :apply, :lookup)
end

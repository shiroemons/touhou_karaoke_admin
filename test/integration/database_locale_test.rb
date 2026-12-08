# frozen_string_literal: true

require 'test_helper'

# OS のロケールで並べる DB は、PostgreSQL の起動環境が変わるとインデックスが壊れ、登録済みの行を見つけられなくなる
class DatabaseLocaleTest < ActiveSupport::TestCase
  test '文字の並び順が OS のロケールに左右されない' do
    database = ActiveRecord::Base.connection.select_one(<<~SQL.squish)
      SELECT datname, datlocprovider, datlocale, datcollate, datctype FROM pg_database WHERE datname = current_database()
    SQL

    assert_equal %w[b C.UTF-8 C C], database.values_at('datlocprovider', 'datlocale', 'datcollate', 'datctype'),
                 "#{database['datname']} は古い設定で作られています。DB を削除して作り直してください（README の「文字の並び順」）"
  end

  test 'どの環境の DB も同じ設定で作る' do
    configurations = ActiveRecord::Base.configurations.configurations
    settings = configurations.map { |config| config.configuration_hash.values_at(:template, :locale_provider, :locale, :collation, :ctype) }

    assert_equal [%w[template0 builtin C.UTF-8 C C]], settings.uniq
  end
end

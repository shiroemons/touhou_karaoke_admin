require 'test_helper'
require 'json'

# CI には just を入れていないため、just を呼ばずに justfile を読んで検査する。
# 引数付きのレシピを足したら、レシピ名を拾う正規表現も直すこと。
class JustfileConsistencyTest < ActiveSupport::TestCase
  test 'Makefile の委譲先が justfile の公開レシピとエイリアスに一致する' do
    recipes = justfile.scan(/^([a-z][a-z0-9-]*):(?!=)/).flatten
    aliases = justfile.scan(/^alias ([a-z][a-z0-9-]*) :=/).flatten
    makefile_tasks = Rails.root.join('Makefile').read[/^TASKS := \\\n(.*?)\n\n/m, 1].split(/[\s\\]+/).reject(&:empty?)

    # help は Makefile 側で Docker の一覧も足して表示するため、独自に定義している
    assert_equal (recipes + aliases - ['help']).sort, makefile_tasks.sort
  end

  test 'justfile の PostgreSQL のデータディレクトリが devbox.json のパッケージと一致する' do
    package = devbox['packages'].keys.grep(/\Apostgresql_\d+\z/).sole
    paths = justfile.scan(%r{virtenv/(postgresql_\d+)/}).flatten.uniq

    assert_equal [package], paths
  end

  test 'justfile が呼ぶ devbox のスクリプトが devbox.json にある' do
    # `{{ devbox_run }} -- <command>` はスクリプトを通らないので除く。`--env` 付きの呼び出し（server）は拾う
    called = justfile.scan(/\{\{ devbox_run \}\} (?:--env \S+ )*(?!--)([a-z][\w:]*)/).flatten.uniq

    assert_not_empty called
    assert_empty called - devbox.dig('shell', 'scripts').keys
  end

  # devbox run を直接書くと、ポートを切り替えたときに 5432 で動く別プロジェクトの PostgreSQL につながる
  test 'レシピは devbox run を直接書かず、PGPORT を渡す devbox_run を使う' do
    assert_empty justfile.lines.grep(/^\s+.*\bdevbox run\b/)
  end

  test 'db-restore の確認文に出すバックアップを devbox.json の db:restore と同じ規則で選ぶ' do
    pattern = 'touhou_karaoke_admin-????????-??????.bak'

    assert_includes devbox.dig('shell', 'scripts', 'db:restore'), pattern
    assert_includes justfile, pattern
  end

  private

  def justfile
    @justfile ||= Rails.root.join('justfile').read
  end

  def devbox
    @devbox ||= JSON.parse(Rails.root.join('devbox.json').read)
  end
end

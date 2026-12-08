require 'test_helper'
require 'open3'
require 'socket'
require 'tmpdir'

# lsof はスタブに置き換え、OWN_PORT で待ち受けるプロセスだけがこのリポジトリのものとして見えるようにする。
# それ以外の待ち受けは lsof に出ないため、他ユーザーのプロセスがポートを使っている状況と同じになる。
class DevboxPortsTest < ActiveSupport::TestCase
  # 並列に走るテスト同士でポートがぶつからないように、テストごとに 10 番号の区画を 1 つ使う。スクリプトは使用中の
  # ポートの次の番号を選ぶので、OS に空きポートを選ばせると、切り替え先が隣のテストのポートと重なることがある。
  # 範囲は、OS が自動で割り当てる番号（macOS は 49152 から、Linux は 32768 から）より下にする
  PORT_BLOCK_SIZE = 10
  PORT_BLOCKS = (20_000...30_000).step(PORT_BLOCK_SIZE).to_a.freeze

  LSOF_STUB = <<~SH.freeze
    #!/bin/sh
    case "$*" in
      *"-d cwd"*) echo "n$PROJECT_ROOT" ;;
      *"TCP:${OWN_PORT:-none} "*) echo 4242 ;;
      *) exit 1 ;;
    esac
  SH

  setup do
    @dir = Dir.mktmpdir
    @state_file = File.join(@dir, 'ports.env')
    File.write(File.join(@dir, 'lsof'), LSOF_STUB)
    File.chmod(0o755, File.join(@dir, 'lsof'))
    @port_block = reserve_port_block
    first_port = @port_block.addr[1]
    @rails_port = first_port + 1
    @pg_port = first_port + 2
    @pc_port = first_port + 3
  end

  teardown do
    @port_block&.close
    FileUtils.remove_entry(@dir)
  end

  test '既定のポートが空いていればそのまま使う' do
    ports, message = run_script('select')

    assert_equal [@rails_port, @pg_port, @pc_port], ports.values_at('RAILS_PORT', 'PG_PORT', 'DEVBOX_PC_PORT_NUM')
    assert_empty message
  end

  test '使用中のポートだけを別のポートに切り替え、後続のコマンドにも引き継ぐ' do
    ports, message = occupy(@pg_port) { run_script('select') }

    assert_equal @rails_port, ports['RAILS_PORT']
    assert_operator ports['PG_PORT'], :>, @pg_port
    assert_includes message, "PostgreSQLのポート #{@pg_port} は使用中のため、#{ports['PG_PORT']} を使用します"
    assert_equal ports['PG_PORT'], current_pg_port
  end

  test '停止後に既定のポートが空けば元のポートに戻る' do
    occupy(@pg_port) { run_script('select') }
    run_script('clear')

    assert_equal @pg_port, current_pg_port
    assert_equal @pg_port, run_script('select').first['PG_PORT']
  end

  test '前回の切り替え先が記録に残っていても、起動時は既定のポートを優先する' do
    occupy(@pg_port) { run_script('select') }

    assert_equal @pg_port, run_script('select').first['PG_PORT']
  end

  test 'このリポジトリの PostgreSQL が残っていれば、そのポートを引き継ぐ' do
    ports, message = occupy(@pg_port) { run_script('select', 'OWN_PORT' => @pg_port.to_s) }

    assert_equal @pg_port, ports['PG_PORT']
    assert_empty message
  end

  test 'Rails だけを起動するときは、起動済みの PostgreSQL のポートを変えない' do
    switched = occupy(@pg_port) { run_script('select') }.first['PG_PORT']
    ports, = occupy(switched) { run_script('new') }

    assert_equal switched, ports['PG_PORT']
    assert_equal switched, current_pg_port
  end

  test '同じポートを指定しても、サービスごとに別のポートを割り当てる' do
    same = @rails_port.to_s
    ports, = run_script('select', 'DEVBOX_PG_PORT' => same, 'DEVBOX_PC_PORT_NUM' => same)

    assert_equal 3, ports.values_at('RAILS_PORT', 'PG_PORT', 'DEVBOX_PC_PORT_NUM').uniq.size
  end

  private

  def run_script(command, env = {})
    stdout, stderr = execute(command, env)
    [stdout.scan(/^(\w+)=(\d+)$/).to_h.transform_values(&:to_i), stderr]
  end

  def current_pg_port
    execute('pg-port').first.to_i
  end

  def execute(command, env = {})
    defaults = {
      'PATH' => "#{@dir}:#{ENV.fetch('PATH')}",
      'PROJECT_ROOT' => Rails.root.to_s,
      'DEVBOX_PORT_STATE_FILE' => @state_file,
      'DEVBOX_RAILS_PORT' => @rails_port.to_s,
      'DEVBOX_PG_PORT' => @pg_port.to_s,
      'DEVBOX_PC_PORT_NUM' => @pc_port.to_s
    }
    stdout, stderr, status = Open3.capture3(defaults.merge(env), 'sh', 'script/devbox-ports', command, chdir: Rails.root.to_s)
    assert_predicate status, :success?, stderr
    [stdout, stderr]
  end

  def occupy(port)
    server = TCPServer.new('127.0.0.1', port)
    yield
  ensure
    server&.close
  end

  # 区画の先頭の番号で待ち受けている間は、ほかのテストがその区画を使えない。残りの番号をテストで使う
  def reserve_port_block
    PORT_BLOCKS.shuffle.each do |first_port|
      server = TCPServer.new('127.0.0.1', first_port)
      return server if (1...PORT_BLOCK_SIZE).none? { |offset| listening?(first_port + offset) }

      server.close
    rescue Errno::EADDRINUSE
      next
    end
    flunk 'テストに使えるポートの区画がありません'
  end

  def listening?(port)
    ['127.0.0.1', '::1'].any? do |host|
      TCPSocket.new(host, port).close
      true
    rescue SystemCallError
      false
    end
  end
end

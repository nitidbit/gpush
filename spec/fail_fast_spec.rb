require "spec_helper"
require "tmpdir"
require_relative "../src/ruby/gpush.rb"
require_relative "./mock_system.rb"

RSpec.describe "fail-fast in parallel_run" do
  around do |example|
    original_handler = Signal.trap("INT", "DEFAULT")
    example.run
  ensure
    InterruptController.uninstall
    Signal.trap("INT", original_handler)
  end

  before do
    Dir.chdir(__dir__)
    stub_const("InterruptController::STOP_GRACE_SECONDS", 0.3)
    InterruptController.install
  end

  let(:dir) { Dir.mktmpdir }

  def path(name) = File.join(dir, name)

  def pid_in(name) = File.read(path(name)).to_i

  def alive?(pid)
    state = `ps -o stat= -p #{pid}`.strip
    !state.empty? && !state.start_with?("Z")
  end

  def wait_for(name) = "while [ ! -s #{path(name)} ]; do sleep 0.05; done"

  # Records its pid in `a`, then runs until stopped
  def slow(name = "slow", before: "")
    {
      "name" => name,
      "shell" => "#{before}echo $$ > #{path("a")}; exec sleep 30",
    }
  end

  # Fails once `slow` is running
  def failing(name = "lint", keys = {})
    {
      "name" => name,
      "shell" => "#{wait_for("a")}; echo LINT-ERROR; exit 1",
      **keys,
    }
  end

  def parallel(*commands, **options)
    result = nil
    output =
      capture_stdout do
        result =
          Command.run_in_parallel?(
            commands,
            options: {
              spinner: false,
              **options,
            },
          )
      end
    [result, output]
  end

  def capture_stdout
    original_stdout = $stdout
    $stdout = StringIO.new
    yield
    $stdout.string
  ensure
    $stdout = original_stdout
  end

  it "stops the other checks when a check fails" do
    result, output = parallel(slow, failing, fail_fast: true)

    expect(result).to be(false)
    expect(alive?(pid_in("a"))).to be(false)
    expect(output).to include(
      "lint failed — stopping the other checks (fail-fast)",
    )
    expect(output).to match(/slow: .*STOPPED.* \(fail-fast: lint\)/)
    expect(output).to match(/lint: .*FAIL/)
  end

  it "reports a stopped run as errors, not an interruption" do
    _, output = parallel(slow, failing, fail_fast: true)

    expect(output).to include("Errors detected")
    expect(output).not_to include("Interruption detected")
  end

  it "shows the failing check's output but hides what the stopped ones printed" do
    _, output =
      parallel(slow(before: "echo PARTIAL-OUTPUT; "), failing, fail_fast: true)

    expect(output).to include("LINT-ERROR")
    expect(output).not_to include("PARTIAL-OUTPUT")
  end

  it "lets the other checks finish when fail-fast is off" do
    finishes = {
      "name" => "slow",
      "shell" => "#{wait_for("done-lint")}; touch #{path("slow-done")}",
    }
    lint = {
      "name" => "lint",
      "shell" => "echo 1 > #{path("done-lint")}; exit 1",
    }

    result, output = parallel(finishes, lint)

    expect(result).to be(false)
    expect(File.exist?(path("slow-done"))).to be(true)
    expect(output).not_to include("fail-fast")
  end

  it "stops the others when the failing check sets fail_fast, though the global setting is off" do
    _, output =
      parallel(slow, failing("lint", "fail_fast" => true), fail_fast: false)

    expect(output).to match(/slow: .*STOPPED.* \(fail-fast: lint\)/)
  end

  it "lets the others finish when the failing check sets fail_fast: false, though the global setting is on" do
    finishes = {
      "name" => "slow",
      "shell" => "#{wait_for("done-lint")}; touch #{path("slow-done")}",
    }
    lint = {
      "name" => "lint",
      "shell" => "echo 1 > #{path("done-lint")}; exit 1",
      "fail_fast" => false,
    }

    _, output = parallel(finishes, lint, fail_fast: true)

    expect(File.exist?(path("slow-done"))).to be(true)
    expect(output).not_to include("STOPPED")
  end

  it "doesn't start a check still in its if check" do
    late = {
      "name" => "late",
      "if" => "#{wait_for("lint-done")}; sleep 0.2",
      "shell" => "touch #{path("late")}",
    }
    lint = {
      "name" => "lint",
      "shell" => "echo 1 > #{path("lint-done")}; exit 1",
    }

    _, output = parallel(late, lint, fail_fast: true)

    expect(File.exist?(path("late"))).to be(false)
    expect(output).to include("lint failed — stopping the other checks")
    expect(output).to match(/late: .*STOPPED.* \(fail-fast: lint\)/)
  end

  it "doesn't fire when the run is cancelled and its checks fail as they're stopped" do
    other = {
      "name" => "other",
      "shell" => "echo $$ > #{path("b")}; exec sleep 30",
    }
    main = Thread.current
    Thread.new do
      sleep 0.05 until File.size?(path("a")) && File.size?(path("b"))
      main.raise SignalException, "TERM"
    end
    output = StringIO.new
    original_stdout = $stdout
    $stdout = output

    begin
      expect {
        Command.run_in_parallel?(
          [slow, other],
          options: {
            spinner: false,
            fail_fast: true,
          },
        )
      }.to raise_error(SignalException)
      # The stopped checks' threads finish after the run has returned
      sleep 0.5
    ensure
      $stdout = original_stdout
    end
    expect(output.string).not_to include("fail-fast")
  end

  it "counts a stopped check that exits 0 as passed" do
    passes = {
      "name" => "passes",
      "shell" => "trap 'exit 0' INT; echo $$ > #{path("a")}; sleep 30 & wait",
    }

    _, output = parallel(passes, failing, fail_fast: true)

    expect(output).to match(/passes: .*SUCCESS/)
  end

  context "when Ctrl-C is pressed while fail-fast is stopping the checks" do
    # Ignores Ctrl-C, so fail-fast's stop can't end it
    let(:stubborn) do
      {
        "name" => "stubborn",
        "shell" => "trap '' INT; echo $$ > #{path("a")}; sleep 30 & wait",
      }
    end
    let(:lint) do
      {
        "name" => "lint",
        "shell" => "#{wait_for("a")}; echo 1 > #{path("lint-done")}; exit 1",
      }
    end

    def press_after_lint_fails(times:)
      Thread.new do
        sleep 0.05 until File.size?(path("lint-done"))
        sleep 0.3
        times.times do
          Process.kill("INT", Process.pid)
          sleep 0.2
        end
      end
    end

    it "does nothing on the first press" do
      press_after_lint_fails(times: 1)
      Thread.new do
        sleep 0.05 until File.size?(path("lint-done"))
        sleep 0.8
        Process.kill("KILL", -Process.getpgid(pid_in("a")))
      end

      result, output = parallel(stubborn, lint, fail_fast: true)

      expect(result).to be(false)
      expect(output).to include(
        "Already stopping (fail-fast); press Ctrl-C again to force quit.",
      )
      expect(output).not_to include("Interruption detected")
    end

    it "force quits on the second press" do
      press_after_lint_fails(times: 2)

      expect { parallel(stubborn, lint, fail_fast: true) }.to raise_error(
        Interrupt,
      )
      expect(alive?(pid_in("a"))).to be(false)
    end
  end
end

RSpec.describe "fail-fast settings" do
  let(:mock_system) { MockSystem.new }
  let(:config) do
    {
      "pre_run" => [{ "name" => "setup", "shell" => "echo SETUP-RAN" }],
      "parallel_run" => [{ "name" => "rspec", "shell" => "echo RSPEC-RAN" }],
    }
  end

  before do
    Dir.chdir(__dir__)
    allow(GitHelper).to receive(:head_sha).and_return("0123456")
    allow(Kernel).to receive(:system) do |*args|
      mock_system.mocked_system_call(
        args.reject { |a| a.is_a?(Hash) }.join(" "),
      )
    end
    allow(Kernel).to receive(:`).and_wrap_original do |_method, *args|
      mock_system.mocked_system_call(args.first)
    end
    allow(YAML).to receive(:load_file).and_return(config)
  end

  def run_gpush(*args)
    output = StringIO.new
    original_stdout = $stdout
    $stdout = output
    error = nil
    begin
      GpushCli.run(args)
    rescue RuntimeError => e
      error = e
    ensure
      $stdout = original_stdout
    end
    [output.string, error]
  end

  def expect_fail_fast(value, *args)
    expect(Command).to receive(:run_in_parallel?).with(
      anything,
      options: hash_including(fail_fast: value),
    ).and_return(true)
    _, error = run_gpush("--dry-run", *args)
    expect(error).to be_nil
  end

  it "takes the global setting from the config" do
    config["fail_fast"] = true
    expect_fail_fast(true)
  end

  it "lets --fail-fast override the config" do
    config["fail_fast"] = false
    expect_fail_fast(true, "--fail-fast")
  end

  it "lets --no-fail-fast override the config" do
    config["fail_fast"] = true
    expect_fail_fast(false, "--no-fail-fast")
  end

  it "doesn't warn about fail_fast as an unknown key" do
    config["fail_fast"] = true
    config["parallel_run"].first["fail_fast"] = false

    output, = run_gpush("--dry-run")

    expect(output).not_to include("Unknown config key")
  end

  it "is a config error on a command outside parallel_run, before anything runs" do
    config["fix"] = [
      { "name" => "autofix", "shell" => "true", "fail_fast" => true },
    ]

    output, error = run_gpush("--dry-run")

    expect(error.message).to eq("Exit called with code 1")
    expect(output).to include(
      "'fail_fast' is only allowed on parallel_run commands; found on 'autofix' in fix",
    )
    expect(output).not_to include("SETUP-RAN")
  end

  it "allows fail_fast in a key that isn't a command section, like a YAML anchor holder" do
    config["x-checks"] = [
      { "name" => "rspec", "shell" => "true", "fail_fast" => true },
    ]

    output, error = run_gpush("--dry-run")

    expect(error).to be_nil
    expect(output).not_to include("only allowed on parallel_run")
  end

  it "is a config error when the top-level fail_fast isn't a boolean" do
    config["fail_fast"] = "yes"

    output, error = run_gpush("--dry-run")

    expect(error.message).to eq("Exit called with code 1")
    expect(output).to include("'fail_fast' must be true or false")
  end

  it "is a config error when a command's fail_fast isn't a boolean" do
    config["parallel_run"].first["fail_fast"] = "yes"

    output, error = run_gpush("--dry-run")

    expect(error.message).to eq("Exit called with code 1")
    expect(output).to include("'fail_fast' on 'rspec' must be true or false")
  end

  it "is rejected by subcommands" do
    output, error = run_gpush("run", "rspec", "--fail-fast")

    expect(error.message).to eq("Exit called with code 1")
    expect(output).to include("invalid option: --fail-fast")
  end

  it "is ignored on the entry gpush run runs" do
    config["parallel_run"].first["fail_fast"] = true

    output, error = run_gpush("run", "rspec")

    expect(error.message).to eq("Exit called with code 0")
    expect(output).to include("RSPEC-RAN")
  end
end

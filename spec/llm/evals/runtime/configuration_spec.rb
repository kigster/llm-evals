# frozen_string_literal: true

RSpec.describe LLM::Evals::Runtime::Configuration do
  subject(:configuration) { described_class.new }

  its(:name) { is_expected.to eq("llm-evals") }
  its(:cases_glob) { is_expected.to eq(described_class::DEFAULT_GLOB) }
  it { is_expected.not_to be_complete }
  it { expect(configuration.config).to eq(File.join(Dir.pwd, ".llm-evals.config.yml")) }
  it { expect(configuration.providers.map(&:name)).to eq(%w[typesafe openrouter]) }
  it { expect(configuration.trackers.names).to eq(%w[braintrust logfire]) }

  it "registers a tracker" do
    configuration.tracker RecordingTracker
    expect(configuration.trackers.named("recording-tracker")).to be(RecordingTracker)
  end

  it "refuses to serve a command without a suite, naming the file and the keys" do
    expect { configuration.require_suite! }
      .to raise_error(LLM::Evals::Error, %r{register an adapter and a scorer in evals/eval_helper\.rb, or set adapter: and scorer: \(with require:\) in #{Regexp.escape(configuration.config)}})
  end

  describe "#resolve_from_config!" do
    let(:dir) { Dir.mktmpdir }
    let(:path) { File.join(dir, ".llm-evals.config.yml") }

    before { configuration.suite "cfg", root: dir }

    after { FileUtils.remove_entry(dir) }

    def write(yaml) = File.write(path, yaml)

    it "fills the adapter and the scorer from the file" do
      write("require: toy_suite/evals\nadapter: ToySuite::Evals::Adapter\nscorer: ToySuite::Evals::Scorer\n")
      expect(configuration.require_suite!.adapter).to be_a(ToySuite::Evals::Adapter)
      expect(configuration.scorer).to be_a(ToySuite::Evals::Scorer)
    end

    it "makes a new adapter of the file's class for each experiment" do
      write("require: toy_suite/evals\nadapter: ToySuite::Evals::Adapter\nscorer: ToySuite::Evals::Scorer\n")
      configuration.require_suite!
      adapters = Array.new(2) { configuration.adapter_for_experiment }
      expect(adapters).to all(be_a(ToySuite::Evals::Adapter))
      expect(adapters.first).not_to be(adapters.last)
    end

    it "resolves the adapter class without building an unused instance" do
      klass = Class.new(LLM::Evals::Testing::EchoAdapter)
      stub_const("SuiteAdapter", klass)
      allow(klass).to receive(:new).and_call_original
      write("adapter: SuiteAdapter\nscorer: ToySuite::Evals::Scorer\n")

      configuration.require_suite!
      expect(configuration).to be_complete
      expect(klass).not_to have_received(:new)

      2.times { configuration.adapter_for_experiment }
      expect(klass).to have_received(:new).twice
    end

    it "reports the config key when the adapter class requires arguments" do
      klass = Class.new(LLM::Evals::Testing::EchoAdapter) do
        def initialize(_optional = nil, client:)
          super()
          @client = client
        end
      end
      stub_const("SuiteAdapter", klass)
      write("adapter: SuiteAdapter\nscorer: ToySuite::Evals::Scorer\n")

      expect { configuration.require_suite! }
        .to raise_error(LLM::Evals::Error, /adapter: SuiteAdapter.*no arguments/)
    end

    it "requires the adapter constant to be a class" do
      stub_const("SuiteAdapter", Module.new)
      write("adapter: SuiteAdapter\nscorer: ToySuite::Evals::Scorer\n")

      expect { configuration.require_suite! }.to raise_error(LLM::Evals::Error, /adapter: SuiteAdapter.*class/)
    end

    it "lets the helper win and fills only what it left unset" do
      adapter = LLM::Evals::Testing::EchoAdapter.new
      configuration.adapter adapter
      write("require: [toy_suite/evals]\nadapter: ToySuite::Evals::Adapter\nscorer: ToySuite::Evals::Scorer\n")
      configuration.require_suite!
      expect(configuration.adapter).to be(adapter)
      expect(configuration.scorer).to be_a(ToySuite::Evals::Scorer)
    end

    it "names the key and the value of a require that fails" do
      write("require: no_such_evals_gem\nadapter: X\nscorer: Y\n")
      expect { configuration.require_suite! }
        .to raise_error(LLM::Evals::Error, /#{Regexp.escape(path)}: require: no_such_evals_gem could not be loaded \(cannot load such file/)
    end

    it "names the key and the value of an unknown constant" do
      write("adapter: ToySuite::Evals::Nope\nscorer: ToySuite::Evals::Scorer\n")
      expect { configuration.require_suite! }
        .to raise_error(LLM::Evals::Error, /#{Regexp.escape(path)}: adapter: ToySuite::Evals::Nope could not be instantiated \(NameError/)
    end

    it "names the key of a constant that cannot be built without arguments" do
      write("adapter: ToySuite::Evals::Adapter\nscorer: LLM::Evals::Scoring::Metric\n")
      expect { configuration.require_suite! }.to raise_error(LLM::Evals::Error, /scorer: LLM::Evals::Scoring::Metric could not be instantiated \(ArgumentError/)
    end

    it "still fails without the keys, naming them" do
      write("request_types: [prompt]\n")
      expect { configuration.require_suite! }.to raise_error(LLM::Evals::Error, /set adapter: and scorer: \(with require:\) in #{Regexp.escape(path)}/)
    end

    it "does nothing once complete" do
      configuration.adapter LLM::Evals::Testing::EchoAdapter.new
      configuration.scorer ToySuite::Evals::Scorer.new
      write("require: no_such_evals_gem\n")
      expect { configuration.require_suite! }.not_to raise_error
    end
  end

  context "when configured" do
    let(:adapter) { LLM::Evals::Testing::EchoAdapter.new }
    let(:scorer) { LLM::Evals.configuration.scorer }
    let(:hook) { -> {} }
    let(:provider) { LLM::Evals::Testing::FakeProvider.new }

    before do
      configuration.suite "s", root: TOY_SUITE, env_files: ["evals/.env"], description: "desc"
      configuration.cases "evals/datasets/*/cases/**/input.txt"
      configuration.adapter adapter
      configuration.scorer scorer
      configuration.before_run(&hook)
      configuration.provider provider
      configuration.config "evals/.llm-evals.config.yml"
      configuration.project "proj"
    end

    it { is_expected.to be_complete }
    it { expect(configuration.require_suite!).to be(configuration) }
    its(:root) { is_expected.to eq(TOY_SUITE) }
    its(:env_files) { is_expected.to eq([File.join(TOY_SUITE, "evals", ".env")]) }
    its(:description) { is_expected.to eq("desc") }
    its(:hooks) { is_expected.to eq([hook]) }
    it { expect(configuration.project).to eq("proj") }
    it { expect(configuration.config).to eq(File.join(TOY_SUITE, "evals", ".llm-evals.config.yml")) }
    it { expect(configuration.lineup.project).to eq("toy-suite") }
    it { expect(configuration.discovery.datasets).to eq(%w[animals colors]) }
    it { expect(configuration.providers.for("fake/x")).to be(provider) }
    it { expect(configuration.runtime).to have_attributes(app_name: "s", hooks: [hook]) }

    it "takes the adapter and the scorer as writers too" do
      configuration.adapter = nil
      configuration.scorer = nil
      expect(configuration).not_to be_complete
    end

    it "gives every experiment the registered instance" do
      expect(configuration.adapter_for_experiment).to be(adapter)
    end
  end

  context "with a factory block" do
    it "builds the verification adapter separately from each experiment adapter" do
      built = []
      configuration.adapter { LLM::Evals::Testing::EchoAdapter.new.tap { built << it } }

      expect(built).to be_empty
      reader = configuration.adapter
      expect(configuration.adapter).to be(reader)
      expect(configuration.adapter_for_experiment).not_to be(reader)
      expect(built.size).to eq(2)
    end

    it "rejects an ambiguous registration" do
      expect { configuration.adapter(LLM::Evals::Testing::EchoAdapter) { LLM::Evals::Testing::EchoAdapter.new } }
        .to raise_error(ArgumentError, "give an adapter or a factory block")
    end
  end

  context "with an adapter class" do
    before { configuration.adapter LLM::Evals::Testing::EchoAdapter }

    it "registers a helper class and checks completeness without building one" do
      klass = Class.new(LLM::Evals::Testing::EchoAdapter)
      allow(klass).to receive(:new).and_call_original
      configuration.adapter klass
      configuration.scorer ToySuite::Evals::Scorer.new

      expect(configuration.require_suite!).to be(configuration)
      expect(klass).not_to have_received(:new)
    end

    it "names the helper adapter and the factory form when arguments are required" do
      klass = Class.new(LLM::Evals::Testing::EchoAdapter) do
        def initialize(client:)
          super()
          @client = client
        end
      end
      stub_const("SuiteAdapter", klass)

      expect { configuration.adapter SuiteAdapter }
        .to raise_error(LLM::Evals::Error, /SuiteAdapter.*no arguments.*c\.adapter/)
    end

    it "names the class if a forwarded constructor fails when used" do
      klass = Class.new(LLM::Evals::Testing::EchoAdapter) do
        def self.new(...) = raise(ArgumentError, "missing client")
      end
      stub_const("SuiteAdapter", klass)
      configuration.adapter klass

      expect { configuration.adapter_for_experiment }.to raise_error(LLM::Evals::Error, /SuiteAdapter.*c\.adapter.*missing client/)
    end

    it "makes a new adapter for each experiment" do
      adapters = Array.new(2) { configuration.adapter_for_experiment }
      expect(adapters).to all(be_a(LLM::Evals::Testing::EchoAdapter))
      expect(adapters.first).not_to be(adapters.last)
    end

    it "reads one adapter of that class for verify and the other commands" do
      expect(configuration.adapter).to be_a(LLM::Evals::Testing::EchoAdapter).and(be(configuration.adapter))
    end

    it "forgets the class when an instance replaces it" do
      instance = LLM::Evals::Testing::EchoAdapter.new
      configuration.adapter = instance
      expect(configuration.adapter_for_experiment).to be(instance)
    end
  end
end

# frozen_string_literal: true

require "rake/testtask"
require "rubocop/rake_task"
require "tmpdir"

# The suite runs once per store (TestStore in test/test_helper.rb), so
# that both answer it alike.
STORES = %w[sequel json].freeze

STORES.each do |kind|
    task("store:#{kind}") { ENV["SESAM_STORE"] = kind }
    Rake::TestTask.new("test:#{kind}") do |task|
        task.libs << "lib" << "test"
        task.pattern = "test/**/*_test.rb"
    end
    task "test:#{kind}" => "store:#{kind}"
end

desc "Run the suite on every store, one after the other"
task test: STORES.map { "test:#{it}" }

RuboCop::RakeTask.new

# The gate's jobs, each a rake task of its own process: they share no
# state (a store is a fresh SQLite in memory or a directory of its
# own), so they run side by side and the gate takes the slowest one's
# time. Their output is printed whole, in this order, once all are
# done, and the gate fails where any one did, naming it.
GATE = [*STORES.map { "test:#{it}" }, "rubocop"].freeze

desc "The gate: the suite on every store, and RuboCop, side by side"
task :gate do
    Dir.mktmpdir("sesam-gate") do |dir|
        logs = GATE.to_h { [it, File.join(dir, "#{it.tr(":", "-")}.log")] }
        pids = GATE.to_h do |job|
            [job, Process.spawn(FileUtils::RUBY, "-S", "rake", job,
                                out: logs[job], err: %i[child out])]
        end
        failed = GATE.reject { Process.wait2(pids[it]).last.success? }
        GATE.each { print File.read(logs[it]) }
        abort "gate failed: #{failed.join(", ")}" unless failed.empty?
    end
end

task default: :gate

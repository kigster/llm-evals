# frozen_string_literal: true

module LLM
  module Evals
    module Trackers
      # Keeps an optional tracker's failures out of the experiment results.
      # @api private
      class Guard
        # @param tracker [Base]
        # @param experiment [Actions::Experiment]
        # @param report_warning [#call] receives a line about a failed callback
        def initialize(tracker, experiment:, report_warning:)
          @tracker = tracker
          @experiment = experiment
          @report_warning = report_warning
          @started = false
        end

        # Starts the tracker and enables its later callbacks if it succeeds.
        # @return [void]
        def start
          protect(:start) do
            @tracker.start(@experiment)
            @started = true
          end
        end

        # @param result [Results::RunResult]
        # @return [void]
        def record(result)
          protect(:record) { @tracker.record(result) } if @started
        end

        # Gives a tracker that started a chance to flush and close.
        # @param summary [Actions::Experiment::Summary]
        # @return [Hash, nil] the tracker's result when successful
        def finish(summary)
          protect(:finish) { @tracker.finish(@experiment, summary) } if @started
        end

        private

        # The local log is required. For other trackers, report the exception
        # type only, since exception messages can contain request credentials.
        # @param callback [Symbol]
        # @return [Object, nil] the callback's result, or nil on failure
        def protect(callback)
          yield
        rescue StandardError => e
          raise if @tracker.is_a?(Local)

          @report_warning.call("[#{@experiment.name}] the #{@tracker.name} tracker failed in #{callback}: #{e.class}")
          nil
        end
      end
    end
  end
end

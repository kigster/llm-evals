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
        # @return [String, nil] the experiment's page, when the tracker has one
        def finish(summary)
          protect(:finish) { @tracker.finish(@experiment, summary)&.fetch(:url, nil) } if @started
        end

        private

        # The local log is required. For other trackers, report the exception's
        # type and where it was raised, but not its message, which can contain
        # request credentials.
        # @param callback [Symbol]
        # @return [Object, nil] the callback's result, or nil on failure
        def protect(callback)
          yield
        rescue StandardError => e
          raise if @tracker.is_a?(Local)

          location = e.backtrace_locations&.first
          where = " at #{location.path}:#{location.lineno}" if location
          @report_warning.call("[#{@experiment.name}] the #{@tracker.name} tracker failed in #{callback}: #{e.class}#{where}")
          nil
        end
      end
    end
  end
end

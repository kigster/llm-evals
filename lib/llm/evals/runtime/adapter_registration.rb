# frozen_string_literal: true

module LLM
  module Evals
    module Runtime
      # Holds how a suite supplies adapters to verification and experiments.
      # @api private
      class AdapterRegistration
        # @param source [Actions::Adapter, Class<Actions::Adapter>, nil] a shared instance or an adapter class
        # @param label [String, nil] the config file and key, when supplied by a file
        # @yield builds one adapter when a helper registers a factory
        def initialize(source = nil, label: nil, &factory)
          @shared = source unless source.is_a?(Class)
          @factory = factory || (constructor(source, label) if source.is_a?(Class))
        end

        # @return [Actions::Adapter] one adapter for commands such as verify
        def reader = @shared || (@reader ||= @factory.call)

        # @return [Actions::Adapter] the shared instance or a fresh adapter
        def for_experiment = @shared || @factory.call

        # @return [Boolean] whether a shared adapter runs code when a dataset is prepared
        def shared_prepare?
          @shared.respond_to?(:prepare) && @shared.method(:prepare).owner != Actions::Adapter
        end

        private

        # Checks the call signature without invoking the constructor.
        # @param klass [Class]
        # @param label [String, nil]
        # @return [Proc]
        def constructor(klass, label)
          message = if label
                      "#{label} must name a class taking no arguments"
                    else
                      "adapter #{klass} must take no arguments; use c.adapter { #{klass}.new(...) } to supply them"
                    end
          new_method = klass.method(:new)
          signature = new_method.owner == Class ? klass.instance_method(:initialize) : new_method
          raise Error, message if signature.parameters.any? { |kind, _| %i[req keyreq].include?(kind) }

          lambda do
            klass.new
          rescue ArgumentError => e
            raise Error, "#{message} (#{e.message})"
          end
        end
      end
    end
  end
end

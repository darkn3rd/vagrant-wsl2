# frozen_string_literal: true

require "open3"

require_relative "errors"

module VagrantPlugins
  module Wsl2
    # Runs wsl.exe.
    module Wsl
      # Without WSL_UTF8, wsl.exe writes its own messages in UTF-16.
      ENVIRONMENT = { "WSL_UTF8" => "1" }.freeze

      # The newest WSL that the plugin was tested with. `vagrant up` and
      # scripts/doctor.ps1 warn about an older one.
      TESTED = "3.0.5"

      # status is nil when wsl.exe itself failed: it then exits with a code
      # outside 0..255, which no guest command can produce.
      Result = Struct.new(:status, :stdout, :stderr) do
        def success? = status == 0

        def output = [stderr, stdout].map(&:strip).reject(&:empty?).join("\n")
      end

      module_function

      def path
        File.join(ENV.fetch("SystemRoot", "C:/Windows").tr("\\", "/"), "System32", "wsl.exe")
      end

      def available?
        File.file?(path)
      end

      # The version in the output of `wsl --version`. Windows translates the text
      # around it, but WSL's own version always comes first.
      def version(output)
        number = output[/\d+(\.\d+)+/]
        number && Gem::Version.new(number)
      end

      # Runs wsl.exe and yields :stdout or :stderr with each piece of output
      # as it arrives.
      def run(*args, stdin: nil, &block)
        capture([ENVIRONMENT, path, *args], stdin: stdin, &block)
      end

      # Like run, but raises when wsl.exe exits with anything but 0.
      def run!(*args)
        result = run(*args)
        return result if result.success?

        raise Errors::WslFailed, command: "wsl.exe #{args.join(" ")}", output: result.output
      end

      def capture(command, stdin: nil)
        output = { stdout: +"", stderr: +"" }
        status = Open3.popen3(*command) do |input, out, err, process|
          [input, out, err].each(&:binmode)
          writer = Thread.new { feed(input, stdin) }
          chunks = Queue.new
          readers = [[:stdout, out], [:stderr, err]].map do |type, io|
            Thread.new { read_text(io) { |text| chunks << [type, text] } }
          end
          closer = Thread.new do
            readers.each(&:join)
            chunks.close
          end
          while (type, text = chunks.pop)
            output[type] << text
            yield type, text if block_given?
          end
          [closer, writer].each(&:join)
          process.value.exitstatus
        end
        status = nil unless (0..255).cover?(status)
        Result.new(status, output[:stdout], output[:stderr])
      end

      def feed(io, data)
        io.write(data) if data
      rescue Errno::EPIPE, Errno::EINVAL
        nil # the command ended without reading all of it
      ensure
        io.close
      end

      # Yields UTF-8 text, holding back a character split between two reads.
      def read_text(io)
        pending = "".b
        loop do
          pending << io.readpartial(65_536)
          tail = incomplete_tail(pending)
          text = pending.byteslice(0, pending.bytesize - tail)
          pending = pending.byteslice(pending.bytesize - tail, tail)
          yield clean(text) unless text.empty?
        end
      rescue EOFError
        yield clean(pending) unless pending.empty?
      end

      # Bytes at the end of data that start a UTF-8 character but don't
      # finish it.
      def incomplete_tail(data)
        1.upto([3, data.bytesize].min) do |back|
          byte = data.getbyte(-back)
          next if byte & 0xC0 == 0x80 # continuation byte: keep looking

          length = if byte >= 0xF0 then 4
                   elsif byte >= 0xE0 then 3
                   elsif byte >= 0xC0 then 2
                   else 1
                   end
          return length > back ? back : 0
        end
        0
      end

      def clean(data)
        data.dup.force_encoding(Encoding::UTF_8).scrub
      end
    end
  end
end

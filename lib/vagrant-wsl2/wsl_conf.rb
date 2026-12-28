# frozen_string_literal: true

module VagrantPlugins
  module Wsl2
    # Changes settings in the text of a wsl.conf and leaves the rest of the
    # file, comments included, as it is.
    module WslConf
      SECTION = /\A\s*\[\s*([^\]]+?)\s*\]/
      SETTING = /\A\s*([^#;=\s][^=]*?)\s*=/

      module_function

      # settings is { "section" => { "key" => value } }; keys may be symbols.
      def merge(text, settings)
        lines = text.lines(chomp: true)
        settings.each do |section, values|
          values.each { |key, value| set(lines, section.to_s, key.to_s, value.to_s) }
        end
        lines.empty? ? "" : "#{lines.join("\n")}\n"
      end

      def set(lines, section, key, value)
        start = lines.index { |line| line[SECTION, 1]&.casecmp?(section) }
        unless start
          lines << "" unless lines.empty? || lines.last.strip.empty?
          lines.push("[#{section}]", "#{key}=#{value}")
          return
        end

        finish = (start + 1...lines.size).find { |i| lines[i].match?(SECTION) } || lines.size
        found = (start + 1...finish).select { |i| lines[i][SETTING, 1]&.casecmp?(key) }
        if found.empty?
          finish -= 1 while finish > start + 1 && lines[finish - 1].strip.empty?
          lines.insert(finish, "#{key}=#{value}")
        else
          found.each { |i| lines[i] = "#{key}=#{value}" unless current(lines[i]) == value }
        end
      end

      def current(line)
        line.split("=", 2).last.strip
      end
    end
  end
end

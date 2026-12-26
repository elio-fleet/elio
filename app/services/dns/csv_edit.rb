require "csv"

# One record at a time in the CSV of a manual DNS source: the pasted text
# stays what the source is read from (Dns::CsvImport), with its header, its
# comments and its column order; only the line of the record changes.
#
#   csv = Dns::CsvEdit.new(text)
#   csv.records                      # [Record(line:, digest:, name:, type:, value:, ttl:, zone:)]
#   csv.find("12-1a2b3c4d")          # nil when the line changed meanwhile
#   csv.save(record, attributes)     # [new text, nil] or [nil, reason]; record nil: a new line
#   csv.remove(record)               # new text
#   csv.to_csv                       # the records read, with a header
class Dns::CsvEdit
  Record = Data.define(:line, :digest, :name, :type, :value, :ttl, :zone) do
    def id = "#{line}-#{digest}"
    def to_param = id
  end

  attr_reader :text

  def initialize(text)
    @text = text.to_s
    @lines = @text.gsub("\r\n", "\n").split("\n", -1)
    @lines.pop while @lines.last&.strip == ""
    read
  end

  attr_reader :records

  def find(id) = records.find { |record| record.id == id.to_s }

  def save(record, attributes)
    values = Dns::CsvImport::COLUMNS.to_h { |column| [ column, attributes[column].to_s.tr("\r\n\t", " ").strip ] }
    if (reason = Dns::CsvImport.invalid_reason(values))
      return [ nil, I18n.t("dns.csv_import.reasons.#{reason}") ]
    end

    row = Dns::CsvImport.row_for(values)
    twin = records.find { |other| other.line != record&.line && same?(Dns::CsvImport.row_for(cells_of(other)), row) }
    return [ nil, I18n.t("dns.csv_import.reasons.duplicate") ] if twin

    lines = @lines.dup
    lines = complete_header(lines, values)
    record ? lines[record.line - 1] = csv_line(values) : lines << csv_line(values)
    [ "#{lines.join("\n")}\n", nil ]
  end

  def remove(record)
    lines = @lines.dup
    lines.delete_at(record.line - 1)
    lines.empty? ? "" : "#{lines.join("\n")}\n"
  end

  def to_csv
    CSV.generate do |csv|
      csv << Dns::CsvImport::COLUMNS
      Dns::CsvImport.parse(text).rows.each { |row| csv << [ row[:name], row[:record_type], row[:value], row[:ttl], row[:zone] ] }
    end
  end

  private

  def read
    refused = Dns::CsvImport.parse(@lines.join("\n")).refused.map(&:line).to_set
    first = Dns::CsvImport.first_line(@lines)
    @columns = Dns::CsvImport::COLUMNS
    @separator = nil
    @records = @lines.first(Dns::CsvImport::MAX_LINES).each.with_index(1).filter_map do |raw, number|
      line = raw.strip
      next if line.empty? || line.start_with?("#")

      @separator ||= Dns::CsvImport.separator(line)
      cells = Dns::CsvImport.cells(line)
      if number == first && Dns::CsvImport.header?(cells)
        @columns = cells.map(&:downcase)
        @header = number
        next
      end
      next if refused.include?(number)

      values = @columns.zip(cells).to_h
      Record.new(line: number, digest: Digest::SHA256.hexdigest(line).first(8), name: values["name"], type: values["type"].to_s.upcase, value: values["value"], ttl: values["ttl"].presence, zone: values["zone"].presence)
    end
    @separator ||= ","
  end

  def cells_of(record) = { "name" => record.name, "type" => record.type, "value" => record.value, "ttl" => record.ttl, "zone" => record.zone }

  def same?(one, other) = %i[name record_type value].all? { |key| one[key] == other[key] }

  # A TTL or a zone typed for a record whose header has no such column: the column is added at the end.
  def complete_header(lines, values)
    missing = %w[ttl zone].select { |column| values[column].present? && @columns.exclude?(column) }
    return lines if missing.empty?

    @columns += missing
    lines[@header - 1] = CSV.generate_line(@columns, col_sep: @separator).chomp
    lines
  end

  # Columns Elio does not read stay empty on the edited line.
  def csv_line(values)
    cells = @columns.map { |column| values[column].presence }
    cells.pop while cells.last.nil?
    CSV.generate_line(cells, col_sep: @separator).chomp
  end
end

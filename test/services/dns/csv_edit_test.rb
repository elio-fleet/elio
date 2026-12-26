require "test_helper"

class Dns::CsvEditTest < ActiveSupport::TestCase
  TEXT = "# office\nvalue;name;type;note\n10.0.0.5;nas.office.lan;A;the old one\nbad line\n10.0.0.6;print.office.lan;a;\n".freeze

  test "lists the records the source reads, not the comments, the header or the refused lines" do
    records = Dns::CsvEdit.new(TEXT).records
    assert_equal [ [ 3, "nas.office.lan", "A", "10.0.0.5" ], [ 5, "print.office.lan", "A", "10.0.0.6" ] ], records.map { |record| [ record.line, record.name, record.type, record.value ] }
  end

  test "changes one line only, in the order and with the separator of the source" do
    csv = Dns::CsvEdit.new(TEXT)
    text, error = csv.save(csv.records.last, { "name" => "print.office.lan", "type" => "A", "value" => "10.0.0.7" })
    assert_nil error
    assert_equal TEXT.sub("10.0.0.6;print.office.lan;a;", "10.0.0.7;print.office.lan;A"), text
  end

  test "a TTL typed for a source without that column adds it to the header" do
    csv = Dns::CsvEdit.new(TEXT)
    text, = csv.save(csv.records.first, { "name" => "nas.office.lan", "type" => "A", "value" => "10.0.0.5", "ttl" => "300" })
    assert_includes text, "value;name;type;note;ttl\n10.0.0.5;nas.office.lan;A;;300"
    assert_equal [ 300, nil ], Dns::CsvImport.parse(text).rows.map { |row| row[:ttl] }
  end

  test "adds a record, refuses what the import would refuse and a duplicate" do
    csv = Dns::CsvEdit.new(TEXT)
    text, = csv.save(nil, { "name" => "Wiki.office.lan.", "type" => "CNAME", "value" => "nas.office.lan" })
    assert_equal [ "nas.office.lan", "print.office.lan", "wiki.office.lan" ], Dns::CsvImport.parse(text).rows.map { |row| row[:name] }

    assert_equal [ nil, I18n.t("dns.csv_import.reasons.ipv4") ], csv.save(nil, { "name" => "x.office.lan", "type" => "A", "value" => "2001:db8::1" })
    assert_equal [ nil, I18n.t("dns.csv_import.reasons.duplicate") ], csv.save(nil, { "name" => "NAS.office.lan", "type" => "A", "value" => "10.0.0.5" })
    text, = Dns::CsvEdit.new("").save(nil, { "name" => "a.office.lan", "type" => "A", "value" => "10.0.0.1\nb.office.lan,A,10.0.0.2" })
    assert_nil text, "one line at a time"
  end

  test "removes a line; a line that changed is not found" do
    csv = Dns::CsvEdit.new(TEXT)
    record = csv.records.first
    text = csv.remove(record)
    assert_equal TEXT.sub("10.0.0.5;nas.office.lan;A;the old one\n", ""), text
    assert_equal record, csv.find(record.id)
    assert_nil Dns::CsvEdit.new(TEXT.sub("10.0.0.5", "10.0.0.8")).find(record.id)
  end

  test "exports what is read, and the export is read the same" do
    export = Dns::CsvEdit.new(TEXT).to_csv
    assert_equal "name,type,value,ttl,zone\nnas.office.lan,A,10.0.0.5,,office.lan\nprint.office.lan,A,10.0.0.6,,office.lan\n", export
    assert_equal Dns::CsvImport.parse(TEXT).rows, Dns::CsvImport.parse(export).rows
  end
end

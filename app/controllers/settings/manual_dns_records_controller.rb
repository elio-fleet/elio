module Settings
  # The records of a manual DNS source (Integrations::ManualDns), one by one:
  # added, changed or removed without pasting the whole CSV again, and the
  # CSV to download (admins, like the source itself).
  class ManualDnsRecordsController < ApplicationController
    PER_PAGE = 100

    require_permission :administer

    before_action :set_connection
    before_action :set_record, only: %i[edit update destroy]

    def index
      respond_to do |format|
        format.csv { send_data @csv.to_csv, filename: "elio-dns-#{@connection.label.parameterize.presence || @connection.id}-#{Date.current.iso8601}.csv", type: "text/csv" }
        format.html do
          @q = params[:q].to_s.strip.first(100)
          records = @csv.records
          records = records.select { |record| "#{record.name} #{record.value}".downcase.include?(@q.downcase) } if @q.present?
          @pager = paginate(records, per_page: PER_PAGE)
        end
      end
    end

    def new
      @values = {}
    end

    def create
      save(nil, :new, t("manual_dns_records_controller.added"))
    end

    def edit
      @values = { "name" => @record.name, "type" => @record.type, "value" => @record.value, "ttl" => @record.ttl, "zone" => @record.zone }
    end

    def update
      save(@record, :edit, t("manual_dns_records_controller.saved"))
    end

    def destroy
      text = @csv.remove(@record)
      return redirect_to(records_path, alert: t("manual_dns_records_controller.last_one"), status: :see_other) if text.blank?

      store(text)
      redirect_to records_path, notice: t("manual_dns_records_controller.removed", name: @record.name), status: :see_other
    end

    private

    def set_connection
      @integration = Integration.find_by!(kind: Integrations::ManualDns.key)
      @connection = @integration.connections.find(params[:connection_id])
      @csv = Dns::CsvEdit.new(@connection.value(:records))
    end

    # Someone may have changed the source meanwhile: the line is then not the one shown.
    def set_record
      @record = @csv.find(params[:id]) or redirect_to(records_path, alert: t("manual_dns_records_controller.changed"), status: :see_other)
    end

    def save(record, form, notice)
      @values = params.expect(record: Dns::CsvImport::COLUMNS.map(&:to_sym)).to_h
      text, @error = @csv.save(record, @values)
      return render(form, status: :unprocessable_entity) if @error

      store(text)
      redirect_to records_path, notice: notice, status: :see_other
    end

    # Read at once when the extension is on (nothing to fetch: it is the text just saved).
    def store(text)
      @connection.assign_form("records" => text)
      @connection.save!
      @connection.sync! if @integration.enabled?
    end

    def records_path = settings_manual_dns_records_path(@connection)
  end
end

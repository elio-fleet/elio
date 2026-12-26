# Where a keyring key's key is installed, from the AccountSnapshots (last known
# keys of each server account), with the active temporary accesses.
class Keys::PublicKeyAccessOverview
  Access = Data.define(:server, :unix_user, :read_at, :temporary_access)

  # The accesses of several keys at once ("My SSH keys"), by public_key id,
  # without the detail of the temporary ones. Only the snapshots containing one of the
  # key blobs are loaded (a blob is base64: no LIKE wildcard in it).
  def self.by_public_key(public_keys)
    keys = public_keys.filter_map { |public_key| [ public_key, public_key.authorized_key ] if public_key.authorized_key }
    return {} if keys.empty?

    patterns = keys.map { |_, key| "%#{AccountSnapshot.sanitize_sql_like(key.key)}%" }
    snapshots = AccountSnapshot.where("content LIKE ANY (ARRAY[?])", patterns).includes(:server).to_a
                               .sort_by { |snapshot| [ snapshot.server.name.downcase, snapshot.unix_user ] }
    keys.to_h do |public_key, key|
      found = snapshots.select { |snapshot| snapshot.fingerprints.include?(key.fingerprint) }
      [ public_key.id, found.map { |snapshot| Access.new(snapshot.server, snapshot.unix_user, snapshot.read_at, nil) } ]
    end
  end

  def initialize(public_key)
    @public_key = public_key
  end

  def accesses
    temporary = TemporaryAccess.active.where(fingerprint: @public_key.fingerprint).index_by { |access| [ access.server_id, access.unix_user ] }

    AccountSnapshot.with_fingerprint(@public_key.fingerprint)
                   .sort_by { |snapshot| [ snapshot.server.name.downcase, snapshot.unix_user ] }
                   .map { |snapshot| Access.new(snapshot.server, snapshot.unix_user, snapshot.read_at, temporary[[ snapshot.server_id, snapshot.unix_user ]]) }
  end
end

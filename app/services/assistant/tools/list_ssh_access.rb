# Who can log in where: the public keys in the authorized_keys files, as last
# read. Names and fingerprints only, never a key.
class Assistant::Tools::ListSshAccess < Assistant::Tool
  SHOW = %w[unknown temporary weak root].freeze

  describe "list_ssh_access", "The SSH keys authorized on the accounts of the servers: whose key, on which account, since what reading. " \
                              "known_as: elio (its own key), keyring (a known person or server), extension, tolerated (accepted with a reason) or unknown.", category: "ssh_access",
           properties: { server: SERVER, key: SEARCH.merge(description: "Part of the name of a key or of its owner, or its fingerprint."),
                         show: { type: "string", enum: SHOW, description: "temporary: accesses that end by themselves; weak: DSA or short RSA keys; root: keys on the root account." }, page: PAGE }

  Access = Data.define(:server, :snapshot, :key, :known_as, :name, :owner, :note, :temporary)

  def answer(server: nil, key: nil, show: nil, page: 1)
    servers = servers_in(server: server)
    snapshots = AccountSnapshot.where(server: servers).includes(:server).sort_by { |snapshot| [ snapshot.server.name.downcase, snapshot.unix_user ] }
    accesses = snapshots.flat_map { |snapshot| snapshot.keys.map { |found| access(snapshot, found) } }
    accesses.select! { |access| text_found?(key, access.name, access.owner, access.key.name, access.key.fingerprint) } if key
    accesses.select! { |access| shown?(access, show) } if show
    { **paged(:accesses, accesses, page) { |access| shareable(row(access)) }, oldest_reading_at: time(snapshots.map(&:read_at).min),
      **named(:servers_never_read, servers - snapshots.map(&:server), MAX_UNREAD), url: link(routes.public_keys_path) }
  end

  private

  def shown?(access, show)
    case show
    when "unknown" then access.known_as == "unknown"
    when "temporary" then access.temporary.present?
    when "weak" then access.key.weak?
    when "root" then access.snapshot.unix_user == "root"
    end
  end

  def access(snapshot, key)
    known_as, name, owner, note = identity(key)
    Access.new(server: snapshot.server, snapshot: snapshot, key: key, known_as: known_as, name: name, owner: owner, note: note,
               temporary: temporary[[ snapshot.server_id, snapshot.unix_user, key.fingerprint ]])
  end

  def identity(key)
    return [ "elio", "Elio" ] if key.matches?(app_keys)

    if (known = keyring[key.fingerprint]) then [ "keyring", known.name, known.user&.email ]
    elsif (known = extension_keys[key.fingerprint]) then [ "extension", ([ known["source"], known["name"] ].compact.join(": ") if reads?(:extensions)) ]
    elsif (known = tolerated[key.fingerprint]) then [ "tolerated", known.name, nil, known.reason ]
    else [ "unknown" ]
    end
  end

  def app_keys = @app_keys ||= SshKey.app_keys
  def keyring = @keyring ||= PublicKey.includes(:user).index_by(&:fingerprint)
  def extension_keys = @extension_keys ||= Integration.known_keys
  def tolerated = @tolerated ||= ToleratedKey.all.index_by(&:fingerprint)
  def temporary = @temporary ||= TemporaryAccess.active.index_by { |access| [ access.server_id, access.unix_user, access.fingerprint ] }

  def row(access)
    key = access.key
    { server: access.server.name, account: access.snapshot.unix_user, known_as: access.known_as, name: access.name, owner: access.owner, tolerated_because: access.note,
      comment_in_file: key.name, type: key.type, bits: key.rsa_bits, fingerprint: key.fingerprint, weak: (true if key.weak?), restrictions: restrictions(key),
      ends_at: time(access.temporary&.expires_at || key.expires_at), read_at: time(access.snapshot.read_at) }.compact
  end

  # The options in front of the key; the values that tell who or what, not the environment ones.
  def restrictions(key)
    key.option_list.map { |name, value| value && name.in?(%w[from command]) ? "#{name}=#{value}" : name }.presence
  end
end

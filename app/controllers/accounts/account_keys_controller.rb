# "My SSH keys" on the account page: the signed-in user says which keys of
# the keyring are theirs (a person's key nobody owns yet), or that one is not,
# or adds a new key of theirs to the keyring. Used by "Add my key temporarily"
# on the server page.
class AccountKeysController < ApplicationController
  require_permission :operate

  # With `public_key_id`: claims that keyring key. With `public_key`: adds a
  # new person's key to the keyring, owned by the signed-in user.
  def create
    params.key?(:public_key) ? add : claim
  end

  def destroy
    public_key = current_user.public_keys.find(params[:id])
    public_key.update!(user: nil)
    Activity.record!(:public_key_owner_changed, public_key: public_key, fingerprint: public_key.fingerprint, owner: nil)
    redirect_to account_path(anchor: "my-keys"), notice: t("account_keys_controller.released", name: public_key.name), status: :see_other
  end

  private

  def claim
    public_key = PublicKey.of_kind("person").unowned.find(params.expect(:public_key_id))
    public_key.update!(user: current_user)
    Activity.record!(:public_key_owner_changed, public_key: public_key, fingerprint: public_key.fingerprint, owner: current_user.email)
    redirect_to account_path(anchor: "my-keys"), notice: t("account_keys_controller.claimed", name: public_key.name), status: :see_other
  end

  def add
    @new_key = PublicKey.new(params.expect(public_key: %i[name content expires_on]).merge(kind: "person", user: current_user))
    if @new_key.save
      Activity.record!(:public_key_created, public_key: @new_key, fingerprint: @new_key.fingerprint)
      Activity.record!(:public_key_owner_changed, public_key: @new_key, fingerprint: @new_key.fingerprint, owner: current_user.email)
      redirect_to account_path(anchor: "my-keys"), notice: t("account_keys_controller.added", name: @new_key.name), status: :see_other
    else
      render "accounts/show", status: :unprocessable_entity
    end
  end
end

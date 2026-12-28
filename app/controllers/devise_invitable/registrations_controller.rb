class DeviseInvitable::RegistrationsController < Devise::RegistrationsController
  protected

    def build_resource(hash = {})
      build_invited_resource(hash) if resource_class.respond_to?(:invite_key_fields)
      self.resource ||= super
      if self.resource.respond_to?(:registering_directly=) && resource_class.pending_invitations_for(hash).any?
        self.resource.registering_directly = true
      end
      self.resource
    end

    def build_invited_resource(hash)
      invite_keys = resource_class.invite_key_fields
      attributes = hash.with_indifferent_access.slice(*invite_keys)
      return if invite_keys.empty? || invite_keys.any? { |key| attributes[key].blank? }

      self.resource = resource_class.find_first_by_auth_conditions(attributes)
      if self.resource && self.resource.respond_to?(:invited_to_sign_up?) && self.resource.invited_to_sign_up?
        self.resource.attributes = hash
        self.resource.send_confirmation_instructions if self.resource.confirmation_required_for_invited?
      else
        self.resource = nil
      end
    end
end

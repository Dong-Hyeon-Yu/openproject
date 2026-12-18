# frozen_string_literal: true

#-- copyright
# OpenProject is an open source project management software.
# Copyright (C) the OpenProject GmbH
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License version 3.
#
# OpenProject is a fork of ChiliProject, which is a fork of Redmine. The copyright follows:
# Copyright (C) 2006-2013 Jean-Philippe Lang
# Copyright (C) 2010-2013 the ChiliProject Team
#
# This program is free software; you can redistribute it and/or
# modify it under the terms of the GNU General Public License
# as published by the Free Software Foundation; either version 2
# of the License, or (at your option) any later version.
#
# This program is distributed in the hope that it will be useful,
# but WITHOUT ANY WARRANTY; without even the implied warranty of
# MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
# GNU General Public License for more details.
#
# You should have received a copy of the GNU General Public License
# along with this program. If not, see <https://www.gnu.org/licenses/>.
#
# See COPYRIGHT and LICENSE files for more details.
#++

require_relative "../../../../spec_helper"

RSpec.describe OpenProject::LdapDepartments::Hooks::UserLoggedIn do
  subject(:call_hook) { described_class.instance.user_logged_in(user:) }

  let(:user) { create(:user, ldap_auth_source:) }
  let(:ldap_auth_source) { create(:ldap_auth_source) }
  let(:result) { ServiceResult.failure(message: "department connection unavailable") }
  let(:service) { instance_double(LdapDepartments::SynchronizeUserService, call: result) }

  before do
    allow(LdapDepartments::SynchronizeUserService).to receive(:new).with(user).and_return(service)
    allow(Rails.logger).to receive(:warn)
  end

  it "returns the structured failure and explicitly logs the handled login skip" do
    expect(call_hook).to equal(result)
    expect(Rails.logger).to have_received(:warn)
      .with(/Login continues without LDAP department synchronization: department connection unavailable/)
  end
end

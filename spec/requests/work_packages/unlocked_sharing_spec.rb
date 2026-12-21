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

require "spec_helper"

RSpec.describe "Work package sharing unlocked through configuration",
               :skip_csrf,
               type: :rails_request,
               with_config: { unlocked_features: %w[work_package_sharing] } do
  shared_let(:project) { create(:project, public: false) }
  shared_let(:work_package) { create(:work_package, project:) }
  shared_let(:child) { create(:work_package, project:, parent: work_package) }
  shared_let(:recipient) { create(:user) }
  shared_let(:view_role) { create(:view_work_package_role) }
  shared_let(:sharer) do
    role = create(:project_role, permissions: %i[view_work_packages view_shared_work_packages share_work_packages])
    create(:user, member_with_roles: { project => role }, global_permissions: %i[view_all_principals])
  end

  shared_let(:inviter) do
    role = create(:project_role,
                  permissions: %i[view_work_packages view_shared_work_packages share_work_packages
                                  invite_members_by_email])
    create(:user, member_with_roles: { project => role }, global_permissions: %i[view_all_principals])
  end

  let(:turbo_headers) { { "Accept" => Mime[:turbo_stream].to_s } }

  it "links to sharing queries and notifications without upsells", :aggregate_failures do
    login_as(sharer)

    default_queries = WorkPackages::Menu.new(params: {}).default_queries.index_by(&:title)
    %i[shared_with_users shared_with_me].each do |query_key|
      item = default_queries.fetch(I18n.t("js.work_packages.default_queries.#{query_key}"))
      expect(item.href).to start_with("#{work_packages_path}?")
      expect(item.show_enterprise_icon).to be(false)
    end

    notifications_menu = Notifications::Menu.new(params: {}, current_user: sharer)
    shared = notifications_menu.menu_items.flat_map(&:children).find { |item| item.icon == :"share-android" }
    expect(shared.href).to eq(notifications_center_path(filter: "reason", name: "shared"))
    expect(shared.show_enterprise_icon).to be(false)
  end

  it "grants, lists and revokes access to the selected work package", :aggregate_failures do
    expect(EnterpriseToken).not_to be_active
    login_as(sharer)

    post work_package_members_path(work_package),
         params: { member: { user_ids: [recipient.id], role_id: view_role.id } },
         headers: turbo_headers

    expect(response).to have_http_status(:ok)
    share = Member.find_by!(principal: recipient, entity: work_package)
    expect(share.roles).to contain_exactly(view_role)
    expect(recipient.members.where(project:)).to contain_exactly(share)
    expect(recipient).not_to be_member_of(project)
    expect(WorkPackage.visible(recipient)).to contain_exactly(work_package)
    expect(child).not_to be_visible(recipient)

    get work_package_members_path(work_package), headers: turbo_headers

    expect(response).to have_http_status(:ok)
    expect(page).to have_no_css("#op-enterprise-banner-work-package-sharing")
    row = page.find("[data-test-selector='op-share-dialog-active-user-#{recipient.id}']")
    expect(row).to have_text(recipient.name)
    expect(row).to have_css("[data-active-role-name='#{I18n.t('work_package.permissions.view')}']")

    login_as(recipient)
    expect_shared_with_me_to_list_work_package

    login_as(sharer)
    delete work_package_member_path(work_package, share), headers: turbo_headers

    expect(response).to have_http_status(:ok)
    expect(recipient.members.where(project:)).to be_empty
    expect(WorkPackage.visible(recipient)).to be_empty
  end

  it "invites a person without an account by e-mail", :aggregate_failures do
    login_as(inviter)

    post work_package_members_path(work_package),
         params: { member: { user_ids: ["guest@example.com"], role_id: view_role.id } },
         headers: turbo_headers

    expect(response).to have_http_status(:ok)
    guest = User.find_by!(mail: "guest@example.com")
    expect(guest).to be_invited
    share = Member.find_by!(principal: guest, entity: work_package)
    expect(share.roles).to contain_exactly(view_role)
    expect(guest).not_to be_member_of(project)
    expect(WorkPackage.visible(guest)).to contain_exactly(work_package)
  end

  it "does not invite by e-mail without the invite permission" do
    login_as(sharer)

    post work_package_members_path(work_package),
         params: { member: { user_ids: ["guest@example.com"], role_id: view_role.id } },
         headers: turbo_headers

    expect(User.find_by(mail: "guest@example.com")).to be_nil
  end

  def expect_shared_with_me_to_list_work_package
    get "/api/v3/work_packages", params: { filters: [{ sharedWithMe: { operator: "=", values: ["t"] } }].to_json }

    expect(response).to have_http_status(:ok)
    expect(response.body).to have_json_size(1).at_path("_embedded/elements")
    expect(response.body).to be_json_eql(work_package.id.to_json).at_path("_embedded/elements/0/id")
  end
end

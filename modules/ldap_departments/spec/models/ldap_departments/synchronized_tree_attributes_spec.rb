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

require_relative "../../spec_helper"

RSpec.describe LdapDepartments::SynchronizedTree do
  subject(:tree) do
    build(:ldap_synchronized_tree,
          ldap_auth_source:,
          source_type:,
          department_name_attribute: attribute,
          name_prefix: prefix)
  end

  let(:ldap_auth_source) { create(:ldap_auth_source) }
  let(:source_type) { :user_attribute }
  let(:attribute) { "department" }
  let(:prefix) { "[부서] " }

  it "requires the attribute and prefix for user attribute sources" do
    expect(tree).to be_valid

    tree.department_name_attribute = nil
    expect(tree).not_to be_valid
    expect(tree.errors[:department_name_attribute]).to be_present

    tree.department_name_attribute = "department"
    tree.name_prefix = ""
    expect(tree).not_to be_valid
    expect(tree.errors[:name_prefix]).to be_present
  end

  context "with an organizational unit source" do
    let(:source_type) { :organizational_unit }
    let(:attribute) { nil }
    let(:prefix) { nil }

    it "rejects attribute-only settings" do
      tree.department_name_attribute = "department"
      tree.name_prefix = "[부서] "

      expect(tree).not_to be_valid
      expect(tree.errors[:department_name_attribute]).to be_present
      expect(tree.errors[:name_prefix]).to be_present
    end
  end

  it "normalizes keys without changing the displayed UTF-8 name" do
    expect(tree.attribute_key(" Platform ")).to eq("platform")
    expect(tree.attribute_key(" \t ")).to be_nil
    expect(tree.attribute_key("연구개발")).to eq("연구개발")
    expect(tree.attribute_name(" 연구개발 ")).to eq("[부서] 연구개발")
  end
end

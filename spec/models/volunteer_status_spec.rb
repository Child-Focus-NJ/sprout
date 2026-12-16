# frozen_string_literal: true

require "rails_helper"

RSpec.describe VolunteerStatus, type: :model do
  it "requires a unique key, a unique name and a position" do
    expect(described_class.new(key: "inquiry", name: "New", position: 7)).not_to be_valid
    expect(described_class.new(key: "on_hold", name: "Inquiry", position: 7)).not_to be_valid
    expect(described_class.new(key: "on_hold", name: "On hold")).not_to be_valid
    expect(described_class.new(key: "on_hold", name: "On hold", position: 7)).to be_valid
  end

  describe "a status linked to a note category" do
    let(:deactivated) { described_class.find_by!(key: "deactivated") }
    let!(:category) { NoteCategory.create!(key: "deactivated", name: "Deactivated", volunteer_status_key: "deactivated") }

    it "won't take another note category's name" do
      NoteCategory.create!(name: "Availability")

      expect(deactivated.update(name: "Availability")).to be false
      expect(deactivated.errors.full_messages).to include("Name is already used by another note category")
      expect(deactivated.reload.name).to eq("Deactivated")
      expect(category.reload.name).to eq("Deactivated")
    end
  end

  describe ".names" do
    it "lists every status's name in funnel order, whatever order the rows were added in" do
      described_class.find_by!(key: "inquiry").destroy!
      described_class.create!(key: "inquiry", name: "New inquiry", position: 1)

      expect(described_class.names.to_a).to eq([
        [ "inquiry", "New inquiry" ],
        [ "registered_for_info_session", "Registered for info session" ],
        [ "application_eligible", "Application eligible" ],
        [ "application_sent", "Application sent" ],
        [ "applied", "Applied" ],
        [ "deactivated", "Deactivated" ]
      ])
    end

    it "does not add a missing status" do
      described_class.find_by!(key: "deactivated").destroy!

      expect { described_class.names }.not_to change(described_class, :count)
      expect(described_class.names).not_to have_key("deactivated")
    end
  end
end

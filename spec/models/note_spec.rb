# frozen_string_literal: true

require "rails_helper"

RSpec.describe Note, type: :model do
  let(:user) { create(:user) }
  let(:volunteer) { create(:volunteer) }

  it "is a plain Note when no category is given" do
    note = volunteer.add_staff_note!(content: "Left voicemail", user: user)

    expect(note.note_category).to eq(NoteCategory.default)
  end

  describe "#deletable_by?" do
    it "allows authors to delete their own manual notes" do
      note = volunteer.add_staff_note!(content: "Duplicate note", user: user)

      expect(note.deletable_by?(user)).to be true
    end

    it "allows authors to delete notes in custom categories" do
      category = create(:note_category, name: "Phone call")
      note = volunteer.add_staff_note!(content: "Duplicate phone call", user: user, note_category: category)

      expect(note.deletable_by?(user)).to be true
    end

    it "does not allow other users or admins to delete someone else's note" do
      note = volunteer.add_staff_note!(content: "Private note", user: user)

      expect(note.deletable_by?(create(:user))).to be false
      expect(note.deletable_by?(create(:user, role: :admin))).to be false
      expect(note.deletable_by?(nil)).to be false
    end

    it "protects automatically generated notes" do
      [ :communication, :status_change, :system ].each do |type|
        note = volunteer.add_staff_note!(content: "Automatic note", user: user, note_type: type)

        expect(note.deletable_by?(user)).to be false
      end
    end

    it "protects notes that update volunteer or session records" do
      categories = NoteCategory::SESSION_OUTCOME_KEYS.map do |key|
        NoteCategory.find_or_create_by!(key: key) do |record|
          record.name = key.humanize
        end
      end
      categories << NoteCategory.create!(key: "deactivated", name: "Deactivated", volunteer_status_key: "deactivated")

      categories.each do |category|
        note = volunteer.add_staff_note!(content: "Recorded outcome", user: user, note_category: category)

        expect(note.deletable_by?(user)).to be false
      end
    end
  end

  describe "#editable_by?" do
    it "lets only the author edit a note they wrote" do
      note = volunteer.add_staff_note!(content: "Left voicemail", user: user)

      expect(note.editable_by?(user)).to be true
      expect(note.editable_by?(create(:user))).to be false
      expect(note.editable_by?(nil)).to be false
    end

    it "keeps notes logged automatically as recorded" do
      note = volunteer.add_staff_note!(content: "Reminder email sent", user: user, note_type: :communication)

      expect(note.editable_by?(user)).to be false
    end
  end
end

import Foundation
import Testing
@testable import MurmurKit

@Suite struct MetadataTests {
    @Test func tagsThatDifferOnlyInCaseAreOne() {
        var metadata = Metadata()
        metadata.add(tag: "Work")
        metadata.add(tag: "work")
        metadata.add(tag: "  #shopping list ")
        #expect(metadata.tags == ["Work", "shopping list"])
        #expect(metadata.has(tag: "WORK"))

        metadata.remove(tag: "SHOPPING LIST")
        #expect(metadata.tags == ["Work"])
    }

    @Test func aKnownSpellingWins() {
        var metadata = Metadata()
        metadata.add(tag: "todo", known: ["ToDo", "Work"])
        #expect(metadata.tags == ["ToDo"])
    }

    @Test func emptyValuesAreNothing() {
        var metadata = Metadata(contact: "   ", tags: ["", " # "])
        #expect(metadata.isEmpty)
        metadata.contact = " Anna  Example "
        #expect(metadata.contact == "Anna Example")
        metadata.contact = ""
        #expect(metadata.isEmpty)
    }

    @Test func splitsTypedTagsAtCommas() {
        #expect(Metadata.tags(in: "work, #todo ,, shopping list") == ["work", "todo", "shopping list"])
    }

    @Test func listsTagsByUseAndContactsByName() {
        let all = [
            Metadata(contact: "Ben", tags: ["todo", "Work"]),
            Metadata(contact: "anna", tags: ["work"]),
            Metadata(contact: "Ben", tags: ["WORK", "shopping"]),
            Metadata(),
        ]
        #expect(all.tagsByUse == ["Work", "shopping", "todo"])
        #expect(all.contacts == ["anna", "Ben"])
    }
}

@Suite struct DocumentTests {
    @Test func plainTextHasNoFrontMatter() {
        let document = Document(content: "Hallo Anna\n")
        #expect(document.metadata.isEmpty)
        #expect(document.text == "Hallo Anna")
        #expect(document.content == "Hallo Anna\n")
    }

    @Test func writesContactAndTagsAsFrontMatter() {
        let document = Document(metadata: Metadata(contact: "Anna Example", tags: ["shopping", "work"]), text: "Hallo")
        let expected = """
        ---
        contact: Anna Example
        tags:
          - shopping
          - work
        ---
        Hallo

        """
        #expect(document.content == expected)
        #expect(Document(content: expected) == document)
    }

    @Test func readsTheListFormsOtherToolsWrite() {
        let inline = Document(content: "---\ntags: [work, \"a, b\", 'it''s']\ncontact: \"Ben: Example\"\n---\n\nText\n")
        #expect(inline.metadata.tags == ["work", "a, b", "it's"])
        #expect(inline.metadata.contact == "Ben: Example")
        #expect(inline.text == "Text")

        let bare = Document(content: "---\r\ntags: work, todo\r\n---\r\nText\r\n")
        #expect(bare.metadata.tags == ["work", "todo"])
        #expect(bare.text == "Text")
    }

    @Test func keepsWhatItDoesNotKnow() {
        let content = """
        ---
        project: Kitchen
        aliases:
          - one
          - two
        tags:
          - work
        # a comment
        ---
        Text

        """
        var document = Document(content: content)
        #expect(document.metadata.tags == ["work"])
        #expect(document.other == ["project: Kitchen", "aliases:", "  - one", "  - two", "# a comment"])

        document.metadata = Metadata(contact: "Anna")
        #expect(document.content == """
        ---
        contact: Anna
        project: Kitchen
        aliases:
          - one
          - two
        # a comment
        ---
        Text

        """)

        document.metadata = Metadata()
        #expect(document.content.hasPrefix("---\nproject: Kitchen\n"))
    }

    @Test func quotesWhatYamlWouldMisread() {
        let metadata = Metadata(contact: "Dr. No: \"Julius\"", tags: ["2026", "yes", "c#", "plain tag"])
        let content = Document(metadata: metadata, text: "x").content
        #expect(content.contains("contact: \"Dr. No: \\\"Julius\\\"\"\n"))
        #expect(content.contains("  - \"2026\"\n"))
        #expect(content.contains("  - \"yes\"\n"))
        #expect(content.contains("  - \"c#\"\n"))
        #expect(content.contains("  - plain tag\n"))
        #expect(Document(content: content).metadata == metadata)
    }

    @Test func aRuleInTheTextIsNotFrontMatter() {
        let unclosed = Document(content: "---\nJust a line after a rule.\n")
        #expect(unclosed.metadata.isEmpty)
        #expect(unclosed.text == "---\nJust a line after a rule.")

        let later = Document(content: "First line\n---\ntags: [x]\n---\n")
        #expect(later.metadata.isEmpty)
    }
}

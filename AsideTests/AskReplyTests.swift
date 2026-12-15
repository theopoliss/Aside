import Testing
@testable import Aside

struct AskReplyTests {
    @Test func `the closing line of entry numbers is removed and read`() {
        let reply = AskReply.parse("You decided to call Dana first.\n\nENTRIES: 3, 1")
        #expect(reply.text == "You decided to call Dana first.")
        #expect(reply.cited == [3, 1])
    }

    @Test func `a reply that rests on no entries names none`() {
        let reply = AskReply.parse("Nothing in your journal mentions that.\nENTRIES: none")
        #expect(reply.text == "Nothing in your journal mentions that.")
        #expect(reply.cited.isEmpty)
    }

    @Test(arguments: ["E", "ENT", "ENTRIES", "ENTRIES:", "ENTRIES: 2", "ENTRIES: 2,"])
    func `a closing line that is still arriving is never shown`(tail: String) {
        #expect(AskReply.parse("You said so on Sunday.\n" + tail).text == "You said so on Sunday.")
    }

    @Test func `the word in the middle of a sentence is left alone`() {
        let raw = "Across your entries: mostly work.\nEven so, running came up twice."
        #expect(AskReply.parse(raw).text == raw)
        #expect(AskReply.parse(raw).cited.isEmpty)
    }

    @Test func `citations written into the prose are taken out and still counted`() {
        let reply = AskReply.parse("You booked nothing [2]. The calf held [2, 4].")
        #expect(reply.text == "You booked nothing. The calf held.")
        #expect(reply.cited == [2, 4])
    }

    @Test func `a reply is split into paragraphs and list items`() {
        let blocks = AskReply.blocks("""
        Two things keep coming up.

        - **Booking the physio.** You keep meaning to.
        * Answering Berlin.
        1. Call Dana
        2) Decide

        That is all,
        really.
        """)
        #expect(blocks == [
            .paragraph("Two things keep coming up."),
            .item(marker: "•", text: "**Booking the physio.** You keep meaning to."),
            .item(marker: "•", text: "Answering Berlin."),
            .item(marker: "1.", text: "Call Dana"),
            .item(marker: "2.", text: "Decide"),
            .paragraph("That is all,\nreally."),
        ])
    }

    @Test func `a preview is the reply as one plain line`() {
        let reply = "Two things keep coming up.\n\n- **Booking the physio.** You keep meaning to.\n- Answering *Berlin*."
        #expect(AskReply.plainText(reply) == "Two things keep coming up. Booking the physio. You keep meaning to. Answering Berlin.")
        #expect(AskReply.plainText("") == "")
    }

    @Test func `bold at the start of a line is not mistaken for a list item`() {
        #expect(AskReply.blocks("**Mostly work.** And running.") == [.paragraph("**Mostly work.** And running.")])
    }
}

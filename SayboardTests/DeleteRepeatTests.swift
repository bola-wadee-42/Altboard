import Foundation
import Testing

@Suite("DeleteRepeat")
struct DeleteRepeatTests {

  @Test
  func `a short press never repeats`() {
    #expect(DeleteRepeat.stage(elapsed: 0) == .waiting)
    #expect(DeleteRepeat.stage(elapsed: 0.39) == .waiting)
  }

  @Test
  func `stages escalate on schedule`() {
    #expect(DeleteRepeat.stage(elapsed: DeleteRepeat.initialDelay) == .characters)
    #expect(DeleteRepeat.stage(elapsed: 1.79) == .characters)
    #expect(DeleteRepeat.stage(elapsed: 1.8) == .fastCharacters)
    #expect(DeleteRepeat.stage(elapsed: 3.79) == .fastCharacters)
    #expect(DeleteRepeat.stage(elapsed: 3.8) == .words)
    #expect(DeleteRepeat.stage(elapsed: 30) == .words)
  }

  @Test
  func `later stages tick faster, word stage slowest per tick`() {
    #expect(DeleteRepeat.interval(for: .characters) > DeleteRepeat.interval(for: .fastCharacters))
    #expect(DeleteRepeat.interval(for: .words) > DeleteRepeat.interval(for: .characters))
  }

  @Test
  func `word deletion counts the word before the caret`() {
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "hello world") == 5)
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "one two three") == 5)
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "a") == 1)
  }

  @Test
  func `word deletion takes the trailing space with the word`() {
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "hello world ") == 6)
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "hello ") == 6)
  }

  @Test
  func `word deletion works for Arabic`() {
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "السلام عليكم") == 5)
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "السلام عليكم ") == 6)
  }

  @Test
  func `word deletion never stalls on punctuation and is zero on empty`() {
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "hello.") == 1)
    #expect(DeleteRepeat.wordDeletionCount(beforeInput: "") == 0)
  }
}

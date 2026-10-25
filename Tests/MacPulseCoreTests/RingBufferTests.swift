import Testing
@testable import MacPulseCore

struct RingBufferTests {
    @Test func keepsInsertionOrderBeforeFull() {
        var buffer = RingBuffer<Int>(capacity: 3)
        buffer.append(1)
        buffer.append(2)
        #expect(buffer.elements == [1, 2])
        #expect(buffer.last == 2)
    }

    @Test func overwritesOldestWhenFull() {
        var buffer = RingBuffer<Int>(capacity: 3)
        (1...5).forEach { buffer.append($0) }
        #expect(buffer.elements == [3, 4, 5])
        #expect(buffer.count == 3)
        #expect(buffer.last == 5)
    }

    @Test func emptyBuffer() {
        let buffer = RingBuffer<Int>(capacity: 2)
        #expect(buffer.elements.isEmpty)
        #expect(buffer.last == nil)
    }

    @Test func resizingKeepsTheNewest() {
        var buffer = RingBuffer<Int>(capacity: 4)
        (1...6).forEach { buffer.append($0) }
        #expect(buffer.resized(to: 2).elements == [5, 6])
        var grown = buffer.resized(to: 6)
        grown.append(7)
        #expect(grown.elements == [3, 4, 5, 6, 7])
    }
}

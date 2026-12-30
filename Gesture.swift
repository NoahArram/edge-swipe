/// The swipe rules, free of any system API so they can be tested.
struct Finger { let id: Int32; let x, y: Float } // normalized 0...1, origin bottom-left

enum Side { case left, right } // left = brightness, right = volume

struct EdgeGesture {
    var edge: Float = 0.12   // a touch counts only if it starts this close to a side
    var step: Float = 0.06   // vertical travel per level step

    var rest: Float = 0.06   // a touch first seen this close to the bottom is a resting thumb
    private var known = Set<Int32>(), resting = Set<Int32>()

    private(set) var side: Side?   // non-nil while a swipe owns the pointer
    private var finger: Int32 = 0
    private var anchor: Float = 0
    private var blocked = false    // ignore everything until all fingers lift

    /// Feed one frame of touching fingers; returns the steps to apply (+ up, - down).
    mutating func update(_ contacts: [Finger]) -> Int {
        resting.formUnion(contacts.filter { !known.contains($0.id) && $0.y < rest }.map(\.id))
        known = Set(contacts.map(\.id))
        resting.formIntersection(known)
        let fingers = contacts.filter { !resting.contains($0.id) }
        if fingers.isEmpty { side = nil; blocked = false; return 0 }
        if blocked { return 0 }
        guard fingers.count == 1, let f = fingers.first, side == nil || f.id == finger else {
            side = nil; blocked = true; return 0
        }
        guard side != nil else {
            if f.x <= edge { side = .left } else if f.x >= 1 - edge { side = .right } else { blocked = true; return 0 }
            finger = f.id
            anchor = f.y
            return 0
        }
        let steps = Int((f.y - anchor) / step) // truncates toward zero, so both directions need a full step
        anchor += Float(steps) * step
        return steps
    }
}

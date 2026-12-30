var g = EdgeGesture()
func f(_ x: Float, _ y: Float, _ id: Int32 = 1) -> Finger { Finger(id: id, x: x, y: y) }
func check(_ ok: Bool, _ what: String, line: UInt = #line) { precondition(ok, "line \(line): \(what)") }

check(g.update([f(0.05, 0.5)]) == 0 && g.side == .left, "left edge engages")
check(g.update([f(0.05, 0.55)]) == 0, "less than a step")
check(g.update([f(0.05, 0.57)]) == 1, "one step up")
check(g.update([f(0.4, 0.43)]) == -2, "keeps tracking after drifting inward")
check(g.update([]) == 0 && g.side == nil, "lift releases")
check(g.update([f(0.5, 0.5)]) == 0 && g.side == nil, "middle never engages")
check(g.update([f(0.01, 0.9)]) == 0 && g.side == nil, "sliding into the edge does not count")
_ = g.update([])
_ = g.update([f(0.97, 0.2)]); check(g.side == .right, "right edge engages")
check(g.update([f(0.97, 0.2), f(0.5, 0.5, 2)]) == 0 && g.side == nil, "second finger cancels")
check(g.update([f(0.97, 0.9)]) == 0 && g.side == nil, "stays cancelled until all lift")
_ = g.update([])
// From a real log: a thumb rests bottom-right while the left edge is swiped.
check(g.update([f(0.915, 0.003, 5)]) == 0 && g.side == nil, "resting thumb in the right zone engages nothing")
check(g.update([f(0.902, 0.011, 5), f(0.003, 0.779, 11)]) == 0 && g.side == .left, "left works with the thumb down")
check(g.update([f(0.87, 0.02, 5), f(0.003, 0.65, 11)]) == -2, "and tracks")
_ = g.update([f(0.87, 0.02, 5)]); check(g.side == nil, "finger lifts, thumb stays")
_ = g.update([f(0.87, 0.02, 5), f(0.01, 0.5, 12)]); check(g.side == .left, "next swipe without lifting the thumb")
_ = g.update([f(0.01, 0.02, 12)]); check(g.side == .left, "a swipe may end at the bottom")
print("gesture tests passed")

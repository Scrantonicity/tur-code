import Testing
import Foundation
@testable import TurCore

// A screen of 1470 by 956 points with a menu bar of 37 and a Dock of 70 at the bottom.
private let visible = CGRect(x: 0, y: 70, width: 1470, height: 849)

@Test func aWindowWithNoPlaceYetIsCentredAndWhole() {
    #expect(WindowFit.fit(size: CGSize(width: 900, height: 688), in: visible) == CGRect(x: 285, y: 150.5, width: 900, height: 688))
}

@Test func aWindowLargerThanTheScreenIsCutToIt() {
    #expect(WindowFit.fit(size: CGSize(width: 2000, height: 1200), in: visible) == visible)
    #expect(WindowFit.fit(size: CGSize(width: 2000, height: 1200), at: CGPoint(x: 500, y: 500), in: visible) == visible)
    // Only too high: the width and the place across stay.
    #expect(WindowFit.fit(size: CGSize(width: 680, height: 900), at: CGPoint(x: 100, y: 0), in: visible) == CGRect(x: 100, y: 70, width: 680, height: 849))
}

@Test func aPlaceThatPutsAnEdgeOutsideIsMovedBackIn() {
    let size = CGSize(width: 900, height: 688)
    #expect(WindowFit.fit(size: size, at: CGPoint(x: 700, y: 200), in: visible) == CGRect(x: 570, y: 200, width: 900, height: 688))    // the right edge
    #expect(WindowFit.fit(size: size, at: CGPoint(x: 300, y: 10), in: visible) == CGRect(x: 300, y: 70, width: 900, height: 688))     // the bottom, under the Dock
    #expect(WindowFit.fit(size: size, at: CGPoint(x: -40, y: 400), in: visible) == CGRect(x: 0, y: 231, width: 900, height: 688))     // the left and the top
    #expect(WindowFit.fit(size: size, at: CGPoint(x: 200, y: 100), in: visible) == CGRect(x: 200, y: 100, width: 900, height: 688))   // inside: left where it is
}

@Test func theDockAtTheSideAndASecondScreenAreRespected() {
    let beside = CGRect(x: 80, y: 0, width: 1200, height: 775)                 // 1280 by 800 with the Dock on the left
    #expect(WindowFit.fit(size: CGSize(width: 900, height: 688), at: CGPoint(x: 0, y: 0), in: beside) == CGRect(x: 80, y: 0, width: 900, height: 688))
    #expect(WindowFit.fit(size: CGSize(width: 900, height: 800), in: beside) == CGRect(x: 230, y: 0, width: 900, height: 775))
    let second = CGRect(x: -1920, y: 200, width: 1920, height: 1055)           // a screen to the left of the main one
    #expect(WindowFit.fit(size: CGSize(width: 900, height: 688), at: CGPoint(x: -300, y: 300), in: second) == CGRect(x: -900, y: 300, width: 900, height: 688))
}

@Test func theFloatingClockShowsOnlyInABlockAndNeverWithTheShield() {
    #expect(FloatingClock.shows(block: true, shield: false, switchedOn: true))
    #expect(!FloatingClock.shows(block: true, shield: true, switchedOn: true))      // the shield has the clock
    #expect(!FloatingClock.shows(block: false, shield: false, switchedOn: true))
    #expect(!FloatingClock.shows(block: true, shield: false, switchedOn: false))
}

@Test func theFloatingClockStaysWholeOnTheScreen() {
    let size = CGSize(width: 260, height: 52)
    // No place yet: the top corner, under the menu bar.
    #expect(FloatingClock.frame(size: size, saved: nil, in: visible) == CGRect(x: 24, y: 843, width: 260, height: 52))
    // Where it was dragged to.
    #expect(FloatingClock.frame(size: size, saved: CGPoint(x: 600, y: 300), in: visible).origin == CGPoint(x: 600, y: 300))
    // A place saved on a larger screen, and one under the Dock: moved back in, whole.
    #expect(FloatingClock.frame(size: size, saved: CGPoint(x: 2400, y: 1300), in: visible) == CGRect(x: 1210, y: 867, width: 260, height: 52))
    #expect(FloatingClock.frame(size: size, saved: CGPoint(x: -50, y: 0), in: visible) == CGRect(x: 0, y: 70, width: 260, height: 52))
}

package com.artemis.helpermin;

public final class TouchPlanTest {
    private static int checks;

    private static void require(boolean condition, String message) {
        if (!condition) throw new AssertionError(message);
        checks++;
    }

    private static void rejects(Runnable action) {
        try { action.run(); } catch (IllegalArgumentException expected) { checks++; return; }
        throw new AssertionError("invalid gesture accepted");
    }

    public static void main(String[] args) {
        for (String dir : new String[]{"right", "left", "up", "down"}) {
            TouchPlan.Stroke[] one = TouchPlan.swipe(dir, 1, 1080, 2340);
            require(one.length == 1, dir);
            TouchPlan.Stroke s = one[0];
            if (dir.equals("left") || dir.equals("right")) {
                require(s.y1 == s.y2 && (s.x2 > s.x1) == dir.equals("right"), dir);
                TouchPlan.Stroke[] three = TouchPlan.swipe(dir, 3, 1080, 2340);
                require(three.length == 3 && three[0].y1 < three[1].y1 && three[1].y1 < three[2].y1, dir);
                for (TouchPlan.Stroke finger : three) {
                    require(finger.x1 == s.x1 && finger.x2 == s.x2 && finger.y1 == finger.y2
                            && finger.durationMs == three[0].durationMs, dir);
                }
            } else {
                require(s.x1 == s.x2 && (s.y2 > s.y1) == dir.equals("down"), dir);
            }
        }
        TouchPlan.Stroke tap = TouchPlan.tap("0", "2339", 1080, 2340);
        require(tap.x1 == tap.x2 && tap.y1 == tap.y2 && tap.durationMs > 0, "stationary tap");
        TouchPlan.Stroke drag = TouchPlan.drag("540", "900", "800", "2250", "2250", 1080, 2340);
        require(drag.x1 == 540 && drag.y1 == 900 && drag.x2 == 800 && drag.y2 == 2250 && drag.durationMs == 2250,
                "drag coordinates and duration");
        rejects(() -> TouchPlan.swipe("typo", 1, 1080, 2340));
        rejects(() -> TouchPlan.swipe("up", 3, 1080, 2340));
        rejects(() -> TouchPlan.swipe("right", 2, 1080, 2340));
        rejects(() -> TouchPlan.tap("1080", "0", 1080, 2340));
        rejects(() -> TouchPlan.tap("0", "-1", 1080, 2340));
        rejects(() -> TouchPlan.tap("1.2", "0", 1080, 2340));
        rejects(() -> TouchPlan.tap(null, "0", 1080, 2340));
        rejects(() -> TouchPlan.drag("0", "0", "0", "0", "2250", 1080, 2340));
        rejects(() -> TouchPlan.drag("0", "0", "0", "1", "5000", 1080, 2340));
        TouchPlan.Stroke[] phases = TouchPlan.dragPhases(drag);
        require(phases.length == 3, "hold, move, release");
        require(phases[0].x1 == drag.x1 && phases[0].x2 == drag.x1 && phases[0].y2 == drag.y1
                && phases[0].durationMs >= 500, "stationary initial hold");
        require(phases[1] == drag && drag.durationMs >= 1500, "slow move");
        require(phases[2].x1 == drag.x2 && phases[2].x2 == drag.x2 && phases[2].y2 == drag.y2
                && phases[2].durationMs == 300, "stationary end hold");
        require(TouchPlan.DOUBLE_TAP_GAP_MS >= 100 && TouchPlan.DOUBLE_TAP_GAP_MS <= 150, "double-tap gap");
        TouchPlan.Stroke[] poly = TouchPlan.dragPath("540, 1000; 108, 2120; 324,2120; 540,2120; 756,2120",
                "1500", 1080, 2340);
        require(poly.length == 6, "five points make four moves plus holds");
        require(poly[0].x1 == 540 && poly[0].y1 == 1000 && poly[0].durationMs == 550, "polyline start hold");
        for (int i = 1; i <= 4; i++) {
            require(poly[i - 1].x2 == poly[i].x1 && poly[i - 1].y2 == poly[i].y1
                    && poly[i].durationMs == 1500, "continuous, paced move");
        }
        require(poly[1].x2 == 108 && poly[1].y2 == 2120 && poly[2].x2 == 324 && poly[2].y2 == 2120,
                "route passes through the corner and intermediate tab");
        require(poly[5].x1 == 756 && poly[5].x2 == 756 && poly[5].y1 == 2120 && poly[5].durationMs == 300,
                "polyline end hold");
        rejects(() -> TouchPlan.dragPath("1,2", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,2;", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,2;1,2", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,2;3,2340", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,2;3,4,5", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,1;2,2;3,3;4,4;5,5;6,6", "1500", 1080, 2340));
        rejects(() -> TouchPlan.dragPath("1,2;3,4", "3001", 1080, 2340));
        System.out.println("TouchPlan: " + checks + " checks passed");
    }
}

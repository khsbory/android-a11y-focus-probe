package com.artemis.helpermin;

/** Display-space paths for TalkBack gestures, independent of Android dispatch. */
final class TouchPlan {
    static final int DOUBLE_TAP_GAP_MS = 120;
    private static final int DRAG_START_MS = 550, DRAG_END_MS = 300;

    static Stroke[] dragPath(String encoded, String duration, int width, int height) {
        if (encoded.length() > 160) throw new IllegalArgumentException("points is too long");
        String[] points = encoded.split(";", -1);
        if (points.length < 2 || points.length > 5) throw new IllegalArgumentException("points requires 2 to 5 x,y pairs");
        int ms = boundedInt(duration, "duration_ms", 1500, 3000);
        Stroke[] phases = new Stroke[points.length + 1];
        int px = 0, py = 0;
        for (int i = 0; i < points.length; i++) {
            String[] pair = points[i].split(",", -1);
            if (pair.length != 2) throw new IllegalArgumentException("points requires x,y pairs");
            int x = boundedInt(pair[0].trim(), "point " + (i + 1) + " x", 0, width - 1);
            int y = boundedInt(pair[1].trim(), "point " + (i + 1) + " y", 0, height - 1);
            if (i > 0 && x == px && y == py) throw new IllegalArgumentException("consecutive points must differ");
            phases[i] = i == 0 ? new Stroke(x, y, x, y, DRAG_START_MS) : new Stroke(px, py, x, y, ms);
            px = x;
            py = y;
        }
        phases[points.length] = new Stroke(px, py, px, py, DRAG_END_MS);
        return phases;
    }

    static Stroke[] dragPhases(Stroke move) {
        return new Stroke[]{new Stroke(move.x1, move.y1, move.x1, move.y1, DRAG_START_MS), move,
                new Stroke(move.x2, move.y2, move.x2, move.y2, DRAG_END_MS)};
    }

    static final class Stroke {
        final float x1, y1, x2, y2;
        final int durationMs;

        Stroke(float x1, float y1, float x2, float y2, int durationMs) {
            this.x1 = x1;
            this.y1 = y1;
            this.x2 = x2;
            this.y2 = y2;
            this.durationMs = durationMs;
        }
    }

    private TouchPlan() {}

    static Stroke[] swipe(String dir, int fingers, int width, int height) {
        if (fingers != 1 && fingers != 3) throw new IllegalArgumentException("fingers must be 1 or 3");
        switch (dir) {
            case "left":
            case "right":
                Stroke[] paths = new Stroke[fingers];
                boolean right = dir.equals("right");
                for (int i = 0; i < fingers; i++) {
                    float y = height * (0.6f + (i - fingers / 2) * 0.05f);
                    paths[i] = new Stroke(width * (right ? 0.2f : 0.8f), y,
                            width * (right ? 0.8f : 0.2f), y, fingers == 3 ? 250 : 150);
                }
                return paths;
            case "up":
            case "down":
                if (fingers != 1) throw new IllegalArgumentException("three fingers require left or right");
                boolean down = dir.equals("down");
                return new Stroke[]{new Stroke(width * 0.5f, height * (down ? 0.25f : 0.75f),
                        width * 0.5f, height * (down ? 0.75f : 0.25f), 150)};
            default:
                throw new IllegalArgumentException("dir must be left, right, up or down");
        }
    }

    static Stroke tap(String x, String y, int width, int height) {
        int px = boundedInt(x, "x", 0, width - 1);
        int py = boundedInt(y, "y", 0, height - 1);
        return new Stroke(px, py, px, py, 60);
    }

    static Stroke drag(String x1, String y1, String x2, String y2, String duration, int width, int height) {
        int a = boundedInt(x1, "x1", 0, width - 1);
        int b = boundedInt(y1, "y1", 0, height - 1);
        int c = boundedInt(x2, "x2", 0, width - 1);
        int d = boundedInt(y2, "y2", 0, height - 1);
        if (a == c && b == d) throw new IllegalArgumentException("drag endpoints must differ");
        return new Stroke(a, b, c, d, boundedInt(duration, "duration_ms", 1500, 3000));
    }

    static int boundedInt(String value, String name, int min, int max) {
        try {
            int n = Integer.parseInt(value);
            if (n >= min && n <= max) return n;
        } catch (NumberFormatException ignored) {}
        throw new IllegalArgumentException(name + " must be an integer in " + min + ".." + max);
    }
}

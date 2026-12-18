.pragma library

function sleptBetween(prevMs, nowMs, gapMs) {
    return nowMs - prevMs > gapMs;
}

function cameOnline(prev, next) {
    return next === "full" && (prev === "none" || prev === "limited" || prev === "portal");
}

// A check that started while the network was not fully up proves nothing, so it never holds back the next one.
function dueForEventCheck(nowMs, lastCheckMs, minGapMs, lastCheckOnline) {
    return lastCheckOnline !== true || lastCheckMs <= 0 || nowMs - lastCheckMs >= minGapMs;
}

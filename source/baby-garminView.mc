import Toybox.Graphics;
import Toybox.Lang;
import Toybox.Math;
import Toybox.System;
import Toybox.Timer;
import Toybox.Time;
import Toybox.WatchUi;

class baby_garminView extends WatchUi.WatchFace {
    var _animations = [];
    var _animationBag = [];
    var _bagCursor = 0;
    var _activeAnimation = null;
    var _frameIndex = 0;
    var _frameMs = 120;
    var _lastAnimationIndex = -1;
    var _isAnimating = false;
    var _completedCycles = 0;
    var _targetCycles = 1;
    var _activeAnimationName = "";
    var _lastTrigger = "";
    var _autoLoop = false;
    var _animStartMs = 0;
    var _animDriver = 0.0;
    var _refreshDriverActive = false;
    var _startDelayTimer = null;
    var _pendingTrigger = :trigger;
    const ANIMATION_FPS = 7;
    const START_DELAY_MS = 30;
    const ANIM_CX_OFFSET = 27;
    const ANIM_CY = 27;
    const SHOW_DEBUG = true;
    const DEBUG_FONT = Graphics.FONT_TINY;

    function initialize() {
        WatchFace.initialize();
        _loadAnimations();
    }



    function onUpdate(dc as Dc) as Void {
        dc.setColor(Graphics.COLOR_WHITE, Graphics.COLOR_WHITE);
        dc.clear();

        var now = Time.now();
        var info = Time.Gregorian.info(now, Time.FORMAT_SHORT);
        var timeString = Lang.format("$1$:$2$", [info.hour.format("%02d"), info.min.format("%02d")]);
        dc.setColor(Graphics.COLOR_BLACK, Graphics.COLOR_WHITE);
        dc.drawText(4, 4, Graphics.FONT_XTINY, timeString, Graphics.TEXT_JUSTIFY_LEFT);

        _syncAnimationToTime();

        if (_isAnimating && _activeAnimation != null) {
            var frames = (_activeAnimation as Dictionary)[:frames] as Array;
            var frame = frames[_frameIndex];
            var xCircle = dc.getWidth() - ANIM_CX_OFFSET - (frame.getWidth() / 2);
            var yCircle = ANIM_CY - (frame.getHeight() / 2);
            dc.drawBitmap(xCircle, yCircle, frame);
        }

        if (SHOW_DEBUG) {
            var debugLine1 = "ANIM " + _activeAnimationName + " " + (_frameIndex + 1) + "/" + _getFrameCount();
            var debugLine2 = "CYCLE " + _completedCycles + "/" + _targetCycles + " " + _lastTrigger;
            var debugLine3 = "TRIGGER " + _lastTrigger;
            var debugLine4 = "MODE " + _triggerModeLabel();
            var fh = dc.getFontHeight(DEBUG_FONT);
            var y4 = dc.getHeight() - fh - 2;
            var y3 = y4 - fh - 2;
            var y2 = y3 - fh - 2;
            var y1 = y2 - fh - 2;
            dc.drawText(dc.getWidth() / 2, y1, DEBUG_FONT, debugLine1, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(dc.getWidth() / 2, y2, DEBUG_FONT, debugLine2, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(dc.getWidth() / 2, y3, DEBUG_FONT, debugLine3, Graphics.TEXT_JUSTIFY_CENTER);
            dc.drawText(dc.getWidth() / 2, y4, DEBUG_FONT, debugLine4, Graphics.TEXT_JUSTIFY_CENTER);
        }

    }

    function triggerFromKey(key as Number) as Boolean {
        if (
            key == WatchUi.KEY_LIGHT ||
            key == WatchUi.KEY_START ||
            key == WatchUi.KEY_ENTER ||
            key == WatchUi.KEY_DOWN ||
            key == WatchUi.KEY_UP ||
            key == WatchUi.KEY_MENU
        ) {
            _scheduleAnimationStart(key == WatchUi.KEY_LIGHT ? :light : :trigger);
            return true;
        }
        return false;
    }

    function onKey(key as Number, state as Number) as Boolean {
        return triggerFromKey(key);
    }

    // Gesture-like trigger: user raises wrist / watch wakes to full updates.
    // This is typically more reliable than KEY_LIGHT for watchfaces.
    function onExitSleep() as Void {
        _scheduleAnimationStart(:gesture);
    }

    function onEnterSleep() as Void {
        _stopAnimation();
    }

    function onShow() as Void {
        _ensureRefreshDriver();
    }

    function _scheduleAnimationStart(reason as Symbol) as Void {
        _pendingTrigger = reason;
        if (_startDelayTimer != null) {
            (_startDelayTimer as Timer.Timer).stop();
        }
        _startDelayTimer = new Timer.Timer();
        (_startDelayTimer as Timer.Timer).start(method(:_onStartDelayDone), START_DELAY_MS, false);
    }

    function _onStartDelayDone() as Void {
        _startDelayTimer = null;
        _startAnimationNow(_pendingTrigger);
    }

    function _startAnimationNow(reason as Symbol) as Void {
        if (_animations.size() == 0) {
            return;
        }

        var animationIndex = _pickAnimationIndex(reason);
        _activeAnimation = _animations[animationIndex];
        _lastAnimationIndex = animationIndex;
        _activeAnimationName = ((_activeAnimation as Dictionary)[:name] as String);
        _lastTrigger = reason.toString();

        var frames = (_activeAnimation as Dictionary)[:frames] as Array;
        _frameMs = (1000 / ANIMATION_FPS) * 2;
        _targetCycles = ((_activeAnimation as Dictionary)[:cycles] as Number);
        _frameIndex = 0;
        _completedCycles = 0;
        _isAnimating = true;
        _animStartMs = System.getTimer();

        // Request higher redraw cadence while animation is active.
        _ensureRefreshDriver();
        WatchUi.requestUpdate();
    }

    function _stopAnimation() as Void {
        _isAnimating = false;
        WatchUi.requestUpdate();
    }

    function _ensureRefreshDriver() as Void {
        if (_refreshDriverActive) {
            return;
        }
        _refreshDriverActive = true;
        WatchUi.animate(
            self,
            :_animDriver,
            WatchUi.ANIM_TYPE_LINEAR,
            0.0,
            1.0,
            2.0,
            method(:_onRefreshDriverDone)
        );
    }

    function _onRefreshDriverDone() as Void {
        _refreshDriverActive = false;
        if (_isAnimating || _autoLoop) {
            _ensureRefreshDriver();
            WatchUi.requestUpdate();
        }
    }

    function _syncAnimationToTime() as Void {
        if (!_isAnimating || _activeAnimation == null) {
            return;
        }

        var frames = (_activeAnimation as Dictionary)[:frames] as Array;
        var totalFramesToPlay = frames.size() * _targetCycles;
        var elapsedMs = System.getTimer() - _animStartMs;
        var playedFrames = Math.floor(elapsedMs / _frameMs);

        if (playedFrames >= totalFramesToPlay) {
            if (_autoLoop) {
                _startAnimationNow(:demo);
            } else {
                _stopAnimation();
            }
            return;
        }

        _frameIndex = playedFrames % frames.size();
        _completedCycles = Math.floor(playedFrames / frames.size());
    }

    function _getFrameCount() as Number {
        if (_activeAnimation == null) {
            return 0;
        }
        var frames = (_activeAnimation as Dictionary)[:frames] as Array;
        return frames.size();
    }

    function _triggerModeLabel() as String {
        return "Gesture";
    }

    function _loadAnimations() as Void {
        var definitions = PiskelAnimations.getDefinitions();
        for (var i = 0; i < definitions.size(); i += 1) {
            var def = definitions[i] as Dictionary;
            var resourceFrames = def[:frames] as Array;
            var loadedFrames = [];
            var cycles = 1;

            for (var j = 0; j < resourceFrames.size(); j += 1) {
                loadedFrames.add(WatchUi.loadResource(resourceFrames[j]));
            }

            _animations.add({
                :name => def[:name],
                :fps => def[:fps],
                :cycles => cycles,
                :frames => loadedFrames
            });
        }
    }

    function _pickAnimationIndex(reason as Symbol) as Number {
        if (_animations.size() <= 1) {
            return 0;
        }

        if (_animationBag.size() == 0 || _bagCursor >= _animationBag.size()) {
            _refillAnimationBag();
        }
        var candidate = _animationBag[_bagCursor] as Number;
        _bagCursor += 1;

        if (candidate == _lastAnimationIndex) {
            if (_animationBag.size() == 0 || _bagCursor >= _animationBag.size()) {
                _refillAnimationBag();
            }
            candidate = _animationBag[_bagCursor] as Number;
            _bagCursor += 1;
        }

        return candidate;
    }

    function _refillAnimationBag() as Void {
        _animationBag = [];
        for (var i = 0; i < _animations.size(); i += 1) {
            _animationBag.add(i);
        }

        // Fisher-Yates shuffle
        for (var j = _animationBag.size() - 1; j > 0; j -= 1) {
            var swapIndex = Math.rand() % (j + 1);
            var tmp = _animationBag[j];
            _animationBag[j] = _animationBag[swapIndex];
            _animationBag[swapIndex] = tmp;
        }
        _bagCursor = 0;
    }
}
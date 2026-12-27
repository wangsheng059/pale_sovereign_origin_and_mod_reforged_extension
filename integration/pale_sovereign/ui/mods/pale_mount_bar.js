// 战斗界面左下角的坐骑状态条：耐久、疲劳（含走位与技能预估）、冲锋是否就绪。
(function () {
    'use strict';

    var P = TacticalScreenTurnSequenceBarModule.prototype;
    var createDIV = P.createDIV, destroyDIV = P.destroyDIV, updateStatsPanel = P.updateStatsPanel;

    function addBar(_row, _style) {
        var box = $('<div class="stats-progressbar-container ui-control-stats-progressbar-container"/>');
        var fill = $('<div class="stats-progressbar ui-control-stats-progressbar ' + _style + '"/>');
        var next = $('<div class="stats-progressbar-preview ui-control-stats-progressbar-preview ' + _style + '"/>');
        var label = $('<div class="stats-progressbar-label text-font-small font-color-progressbar-label"/>');
        _row.append(box.append(fill, next, label));
        return { box: box, fill: fill, next: next, label: label };
    }

    function setWidth(_el, _value, _max, _duration) {
        var width = _max > 0 ? Math.max(0, Math.min(100, _value * 100 / _max)) : 0;
        _el.velocity('stop', true).velocity({ width: width + '%' }, { duration: _duration });
    }

    P.createDIV = function (_parentDiv) {
        createDIV.call(this, _parentDiv);
        var row = $('<div class="pale-mount-bar"/>');
        var icon = $('<img/>');
        row.append($('<div class="pmb-icon"/>').append(icon));
        this.mPaleMountBar = { row: row, icon: icon, dur: addBar(row, 'hitpoints'), fat: addBar(row, 'fatigue'), charge: $('<div class="pmb-charge text-font-small"/>') };
        row.append(this.mPaleMountBar.charge);
        this.mStatsContainer.append(row);
        this.mPaleMount = null;
    };

    P.destroyDIV = function () {
        if (this.mPaleMountBar)
            this.mPaleMountBar.row.unbindTooltip();
        this.mPaleMountBar = null;
        this.mPaleMount = null;
        destroyDIV.call(this);
    };

    P.updateStatsPanel = function (_data) {
        updateStatsPanel.call(this, _data);
        var bar = this.mPaleMountBar;
        if (!bar || _data === null || typeof (_data) != 'object')
            return;

        if ('paleMount' in _data) {
            this.mPaleMount = _data.paleMount;
            this.mStatsContainer.parent().toggleClass('is-pale-mounted', !!this.mPaleMount);
            if (this.mPaleMount) {
                bar.icon.attr('src', Path.GFX + this.mPaleMount.icon);
                bar.row.unbindTooltip();
                bar.row.bindTooltip({ contentType: 'status-effect', entityId: _data.id, statusEffectId: this.mPaleMount.effect });
            }
        }
        var m = this.mPaleMount;
        if (!m)
            return;

        var time = this.mProgressbarMovementDuration;
        var fatigue = 'paleMountFatigue' in _data ? _data.paleMountFatigue : m.fatigue;
        setWidth(bar.dur.fill, m.dur, m.durMax, time);
        setWidth(bar.dur.next, m.dur, m.durMax, time);
        bar.dur.label.text('耐久 ' + m.dur + ' / ' + m.durMax);
        setWidth(bar.fat.fill, m.fatigue, m.fatigueMax, time);
        setWidth(bar.fat.next, fatigue, m.fatigueMax, time);
        bar.fat.label.text('疲劳 ' + fatigue + ' / ' + m.fatigueMax);

        var tired = m.fatigueMax - fatigue < m.chargeCost;
        bar.charge.removeClass('is-ready is-tired')
            .toggleClass('is-ready', m.charge === 0 && !tired).toggleClass('is-tired', m.charge === 0 && tired)
            .text(m.charge < 0 ? '' : m.charge > 0 ? m.charge + '回合后冲' : tired ? '太累难冲' : '冲锋就绪');
    };

    // A queued Coherent response can arrive after the battle has already closed.
    // Never apply a query to a destroyed bar or another battle's replacement.
    function bindQueryToBar(method, field) {
        var query = P[method];
        if (typeof query !== 'function') return;
        P[method] = function (id, callback) {
            var self = this, bar = this[field];
            if (!bar || typeof callback !== 'function') return query.apply(this, arguments);
            return query.call(this, id, function (value) {
                if (self[field] === bar) return callback(value);
            });
        };
    }

    bindQueryToBar('notifyBackendQueryEntitySkills', 'mSkillsContainer');
    bindQueryToBar('notifyBackendQueryEntityStatusEffects', 'mStatusEffectsContainer');

    P.flashPaleMountBar = function () {
        if (this.mPaleMountBar)
            this.mPaleMountBar.fat.box.stop(true).fadeOut(100).fadeIn(100).fadeOut(100).fadeIn(100).fadeOut(100).fadeIn(100);
    };
})();

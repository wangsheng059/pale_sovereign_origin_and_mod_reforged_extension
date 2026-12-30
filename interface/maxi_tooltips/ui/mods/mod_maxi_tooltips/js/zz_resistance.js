// Coherent GT uses ES5. Keep the image and its value inside one non-breaking cell.
(function () {
    'use strict';
    var previous = TooltipModule.prototype.addContentTextDiv;
    var group = function (items, first, end) {
        var row = $('<div class="fh-res-row"></div>'), i, item, cell, image;
        for (i = first; i < end; ++i) {
            item = items[i];
            cell = $('<div class="fh-res-cell"></div>');
            cell.addClass(item.negative ? 'weak' : (item.positive ? 'strong' : 'neutral'));
            if (item.selected) { cell.addClass('focused'); }
            image = $('<img />').attr('src', 'coui://gfx/ui/fh/resist/' + item.key + '.png');
            image.attr('alt', item.label).attr('title', item.label);
            cell.append(image).append($('<div class="fh-res-value"></div>').text(item.value));
            row.append(cell);
        }
        return row;
    };

    TooltipModule.prototype.addContentTextDiv = function (parent, data, child, full) {
        if (!data || (!data.fhResist && data.fhResistActor == null)) {
            var baseRet = previous.apply(this, arguments);
            if (baseRet && typeof baseRet.addClass === 'function' && data && data.maxiCompactRow) {
                baseRet.addClass('maxi-tt-compact-row');
                if (data.maxiEffectsRow) { baseRet.addClass('maxi-tt-effects-row'); }
            }
            return baseRet;
        }
        var old = parent.children('.fh-res-slot');
        if (old.length) { return old.first(); }
        var box = $('<div class="fh-res-slot"></div>'), signature = null, count = 0;
        parent.append(box);
        var resize = function () {
            // Keep the native tooltip width. Five or six sparse cells fit on a 240px line.
            var w = parent.innerWidth() || 240;
            box.toggleClass('compact', count * 40 > w);
        };
        var render = function (items) {
            var next = JSON.stringify(items);
            if (next === signature) { return; }
            signature = next;
            count = items.length;
            box.empty().toggleClass('fh-res-box', items.length > 0);
            if (!items.length) { box.hide(); return; }
            var first = items.length <= 4 ? items.length : (items.length <= 6 ? 3 : 4);
            box.append(group(items, 0, first));
            if (first < items.length) { box.append(group(items, first, items.length)); }
            box.show();
            resize();
        };
        render(data.fhResist || []);
        window.setTimeout(resize, 0);

        // Only a visible tooltip polls. One request at a time, no retained actor or global timer.
        if (data.fhResistActor != null) {
            var screen = window.Screens && window.Screens.TacticalScreen;
            var active = function () {
                return screen && screen.mSQHandle != null && $.contains(document, box[0]) &&
                    box.closest('.tooltip-module').is(':visible');
            };
            var poll = function () {
                if (!active()) { return; }
                SQ.call(screen.mSQHandle, 'onMaxiResistanceQuery',
                    { actorID: data.fhResistActor, focus: data.fhFocus || 0 }, function (answer) {
                        if (!active()) { return; }
                        if (!answer || !answer.cells) { render([]); return; }
                        render(answer.cells);
                        window.setTimeout(poll, 250);
                    });
            };
            window.setTimeout(poll, 250);
        }
        return box;
    };

    // Decorate oil application active skill buttons with main/offhand & replaced-element badges.
    if (typeof TacticalScreenTurnSequenceBarModule !== 'undefined' && TacticalScreenTurnSequenceBarModule.prototype && typeof TacticalScreenTurnSequenceBarModule.prototype.addSkillToList === 'function') {
        var prevAddSkill = TacticalScreenTurnSequenceBarModule.prototype.addSkillToList;
        TacticalScreenTurnSequenceBarModule.prototype.addSkillToList = function (_entity, _skill, _label) {
            var ret = prevAddSkill.apply(this, arguments);
            if (_skill && typeof _skill.id === 'string' && _skill.id.indexOf('actives.fh_apply_oil_') === 0) {
                var match = /^actives\.fh_apply_oil_[a-z]+_(main|off)_([a-z0]+)$/.exec(_skill.id);
                if (match && this.mSkillsContainer) {
                    var skillDiv = this.mSkillsContainer.children('.l-skill').last().find('.skill').first();
                    if (skillDiv.length) {
                        var isMain = match[1] === 'main';
                        var handBadge = $('<div class="fh-oil-hand"></div>').css({
                            'position': 'absolute',
                            'top': '1px',
                            'left': '1px',
                            'z-index': '4',
                            'pointer-events': 'none',
                            'padding': '0 2px',
                            'font-size': '10px',
                            'line-height': '12px',
                            'font-weight': 'bold',
                            'border-radius': '2px',
                            'color': isMain ? '#ffe8a3' : '#d2f0ff',
                            'background': isMain ? 'rgba(66, 36, 14, 0.92)' : 'rgba(18, 48, 66, 0.92)',
                            'border': isMain ? '1px solid #d4a44c' : '1px solid #6ab4d6'
                        }).text(isMain ? '主' : '副');
                        skillDiv.append(handBadge);
                        if (match[2] !== '0') {
                            var repBadge = $('<div class="fh-oil-replace"></div>').css({
                                'position': 'absolute',
                                'bottom': '1px',
                                'right': '1px',
                                'z-index': '4',
                                'pointer-events': 'none',
                                'width': '16px',
                                'height': '16px',
                                'border-radius': '3px',
                                'background': 'rgba(34, 14, 10, 0.92)',
                                'border': '1px solid #d9534f',
                                'box-sizing': 'border-box',
                                'overflow': 'hidden'
                            });
                            repBadge.append($('<img/>').attr('src', 'coui://gfx/ui/fh/resist/' + match[2] + '.png').css({
                                'display': 'block',
                                'width': '14px',
                                'height': '14px'
                            }));
                            skillDiv.append(repBadge);
                        }
                    }
                }
            }
            return ret;
        };
    }
}());

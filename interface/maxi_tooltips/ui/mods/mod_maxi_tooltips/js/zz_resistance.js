// Coherent GT uses ES5. Keep the image and its value inside one non-breaking cell.
(function () {
    'use strict';
    var previous = TooltipModule.prototype.addContentTextDiv;
    var group = function (items, first, end) {
        var row = $('<div class="fh-res-row"></div>'), i, item, cell, image, extra, name;
        for (i = first; i < end; ++i) {
            item = items[i];
            cell = $('<div class="fh-res-cell"></div>');
            cell.addClass(item.negative ? 'weak' : (item.positive ? 'strong' : 'neutral'));
            if (item.selected) { cell.addClass('focused'); }
            image = $('<img />').attr('src', 'coui://gfx/ui/fh/resist/' + item.key + '.png');
            extra = typeof item.details === 'string' ? (item.details ? [item.details] : []) : (item.details || []);
            name = [item.label].concat(extra).join('\n');
            image.attr('alt', item.label).attr('title', name);
            cell.append(image).append($('<div class="fh-res-value"></div>').text(item.value));
            cell.data('description', name);
            row.append(cell);
        }
        return row;
    };
    TooltipModule.prototype.addContentTextDiv = function (parent, data, child, full) {
        if (!data || !data.fhResist) { return previous.apply(this, arguments); }
        var old = parent.children('.fh-res-box');
        if (old.length) { return old.first(); }
        var box = $('<div class="fh-res-box"></div>'), items = data.fhResist;
        var hint = $('<div class="fh-res-hint"></div>').css({
            'width': '100%',
            'box-sizing': 'border-box',
            'padding': '4px 30px 4px 4px',
            'white-space': 'pre-line',
            'word-wrap': 'break-word',
            'word-break': 'break-word'
        }).hide();
        var summary = null;
        var first = Math.min(4, items.length);
        box.append(group(items, 0, first));
        if (first < items.length) { box.append(group(items, first, items.length)); }
        if (data.fhStacks && data.fhStacks.length) {
            var badges = $('<div class="fh-status-strip"></div>');
            $.each(data.fhStacks, function (_, s) {
                var slot = $('<span class="fh-stack"></span>').data('description', s.text);
                slot.append($('<img/>').attr('src', 'coui://gfx/' + s.icon).attr('alt', s.text));
                slot.append($('<b/>').text(s.count));
                badges.append(slot);
            });
            box.append(badges);
        }
        box.append(hint);
        if (typeof data.fhSummary === 'string' && data.fhSummary.length > 0) {
            summary = $('<div class="fh-res-summary"></div>').css({
                'display': 'block',
                'width': '100%',
                'box-sizing': 'border-box',
                'padding': '3px 32px 1px 4px',
                'margin-top': '2px',
                'border-top': '1px dashed rgba(78, 48, 22, 0.28)',
                'font-size': '12px',
                'line-height': '16px',
                'color': '#4a2b17',
                'text-align': 'left',
                'white-space': 'normal',
                'word-wrap': 'break-word',
                'word-break': 'break-word'
            }).text(data.fhSummary);
            box.append(summary);
        }
        if (items.length > 0 || (data.fhStacks && data.fhStacks.length)) {
            var tipText = (typeof data.fhTip === 'string' && data.fhTip.length > 0) ? data.fhTip : '右键锁定后悬停图标看明细';
            var tip = $('<div class="fh-res-tip"></div>').css({
                'display': 'block',
                'width': '100%',
                'box-sizing': 'border-box',
                'padding': '2px 20px 0 4px',
                'font-size': '11px',
                'line-height': '14px',
                'color': '#6d4b2d',
                'text-align': 'center',
                'white-space': 'normal',
                'word-wrap': 'break-word'
            }).text(tipText);
            box.append(tip);
        }
        parent.append(box);
        var resize = function () {
            var w = parent.innerWidth();
            var compact = (w > 0 && w < 352) || (!w && $(window).width() < 1440);
            box.toggleClass('compact', compact);
            // Coherent GT CJK glyph advances exceed layout metrics by ~12%; reserve right padding to prevent right-edge clipping.
            hint.css(compact ? {
                'padding': '4px 30px 4px 4px',
                'font-size': '12px',
                'line-height': '16px'
            } : {
                'padding': '4px 36px 4px 6px',
                'font-size': '13px',
                'line-height': '17px'
            });
            if (summary) {
                summary.css('padding', compact ? '3px 32px 1px 4px' : '3px 50px 1px 6px');
            }
        };
        resize();
        window.setTimeout(resize, 0);
        box.on('mouseenter', '.fh-res-cell, .fh-stack', function () {
            hint.text($(this).data('description')).show();
        });
        box.on('mouseleave', function () { hint.hide(); });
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

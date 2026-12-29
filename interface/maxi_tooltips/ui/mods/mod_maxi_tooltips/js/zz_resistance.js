// Coherent GT uses ES5. Keep the image and its value inside one non-breaking cell.
(function () {
    'use strict';
    var previous = TooltipModule.prototype.addContentTextDiv;
    var group = function (items, first, end) {
        var row = $('<div class="fh-res-row"></div>'), i, item, cell, image, name;
        for (i = first; i < end; ++i) {
            item = items[i];
            cell = $('<div class="fh-res-cell"></div>');
            cell.addClass(item.negative ? 'weak' : (item.positive ? 'strong' : 'neutral'));
            if (item.selected) { cell.addClass('focused'); }
            image = $('<img />').attr('src', 'coui://gfx/ui/fh/resist/' + item.key + '.png');
            name = [item.label].concat(item.details || []).join('\n');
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
        var hint = $('<div class="fh-res-hint"></div>').hide();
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
        parent.append(box);
        var resize = function () {
            var w = parent.innerWidth();
            box.toggleClass('compact', (w > 0 && w < 352) || (!w && $(window).width() < 1440));
        };
        resize();
        window.setTimeout(resize, 0);
        box.on('mouseenter', '.fh-res-cell, .fh-stack', function () {
            hint.text($(this).data('description')).show();
        });
        box.on('mouseleave', function () { hint.hide(); });
        return box;
    };
}());

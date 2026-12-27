/*
 * Black Pyramid - Card Tooltip
 * ----------------------------------------------------------------------------
 * Squirrel-сторона (boss_card_item.nut) вставляет в тултип карточки зверя
 * строку с тегом [img]gfx/ui/bp_cards/card_*.png[/img]. Игра превращает его
 * в обычный <img>.
 *
 * Тег [img] даёт инлайновую картинку, а её строка-контейнер в тултипе ужата
 * по ширине самой картинки — поэтому ни margin:auto, ни text-align на одном
 * контейнере не центрируют её. Решение:
 *   1) CSS задаёт картинке размер и inline-block;
 *   2) JS поднимается от картинки вверх ДО корня тултипа (элемент, в классе
 *      которого есть "tooltip"), растягивает все промежуточные контейнеры на
 *      всю ширину и ставит непосредственному контейнеру картинки
 *      text-align:center. Это центрирует только картинку и не трогает текст
 *      описания (он в соседних строках тултипа).
 *
 * Поиск идёт по части пути "bp_cards/", поэтому затрагиваются только карточки
 * зверей Чёрной Пирамиды.
 * ----------------------------------------------------------------------------
 */
(function () {
	var STYLE_ID = "bp-card-tooltip-style";

	var CSS =
		"img[src*=\"bp_cards/\"]{" +
			"display:inline-block !important;" +  /* инлайн-блок центрируется text-align */
			"width:175px !important;" +            /* размер крупной карточки            */
			"max-width:96% !important;" +
			"height:auto !important;" +
			"margin:9px 0 6px 0 !important;" +
			"vertical-align:middle;" +
		"}";

	function injectStyle() {
		try {
			if (document.getElementById(STYLE_ID)) return;
			var head = document.head ||
			           document.getElementsByTagName("head")[0] ||
			           document.documentElement;
			if (!head) { setTimeout(injectStyle, 200); return; }
			var s = document.createElement("style");
			s.id = STYLE_ID;
			s.type = "text/css";
			s.appendChild(document.createTextNode(CSS));
			head.appendChild(s);
		} catch (e) {}
	}

	// Является ли элемент корнем тултипа (в классе есть "tooltip").
	function isTooltipRoot(el) {
		try {
			var c = el.className;
			if (c == null) return false;
			if (typeof c !== "string" && c.toString) c = c.toString();
			return ("" + c).indexOf("tooltip") >= 0;
		} catch (e) { return false; }
	}

	// Центрирует одну картинку карточки внутри её тултипа.
	function tryCenter(img) {
		try {
			if (!img || img.getAttribute("data-bp-centered") === "1") return;

			var holder = img.parentElement;
			if (!holder) return;

			// Поднимаемся от картинки вверх, собирая контейнеры ДО корня тултипа.
			var chain = [];
			var root = null;
			var el = holder;
			for (var i = 0; i < 16 && el; i++) {
				if (isTooltipRoot(el)) { root = el; break; }
				chain.push(el);
				el = el.parentElement;
			}
			if (root == null) return;                 // корень тултипа не найден — позже
			var contentW = root.clientWidth || 0;
			if (contentW < 120) return;                // тултип ещё не разложен — позже

			// Растягиваем все промежуточные контейнеры (внутри тултипа) на всю ширину.
			for (var k = 0; k < chain.length; k++) {
				chain[k].style.display = "block";
				chain[k].style.width = "100%";
				chain[k].style.boxSizing = "border-box";
			}
			// Непосредственный контейнер картинки центрирует её содержимое.
			holder.style.textAlign = "center";

			img.setAttribute("data-bp-centered", "1");
		} catch (e) {}
	}

	function scanAndCenter() {
		try {
			var imgs = document.querySelectorAll("img[src*=\"bp_cards/\"]");
			for (var i = 0; i < imgs.length; i++) tryCenter(imgs[i]);
		} catch (e) {}
	}

	function start() {
		injectStyle();

		// Основной механизм — опрос по таймеру (не зависит от MutationObserver).
		// Тултип создаётся заново при каждом наведении, поэтому опрос постоянный.
		try { setInterval(scanAndCenter, 60); } catch (e) {}

		// Доп. механизм — мгновенно центрировать при вставке картинки в DOM,
		// если движок поддерживает MutationObserver. Если нет — просто молча
		// работает таймер выше.
		try {
			var target = document.body || document.documentElement;
			if (target && typeof MutationObserver !== "undefined") {
				var obs = new MutationObserver(function () { scanAndCenter(); });
				obs.observe(target, { childList: true, subtree: true });
			}
		} catch (e) {}
	}

	start();
})();

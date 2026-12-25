(function () {
  var stage = document.getElementById("wb-stage");
  if (!stage) return;

  var assetBase = stage.getAttribute("data-asset-base") || "assets/heads/";
  var headImg = document.getElementById("wb-head-img");
  var headInk = document.getElementById("wb-head-ink");
  var charmRig = document.getElementById("wb-charm-rig");
  var charmImg = document.getElementById("wb-charm");
  var sheet = document.getElementById("wb-sheet");

  var matLabel = document.getElementById("wb-mat-label");
  var charmLabel = document.getElementById("wb-charm-label");
  var paperLabel = document.getElementById("wb-paper-label");

  function setActive(groupSelector, target) {
    document.querySelectorAll(groupSelector).forEach(function (el) {
      el.classList.toggle("active", el === target);
      el.setAttribute("aria-pressed", el === target ? "true" : "false");
    });
  }

  function swingCharm() {
    if (!charmImg || !charmRig || charmRig.hidden) return;
    charmImg.classList.remove("swing");
    void charmImg.offsetWidth;
    charmImg.classList.add("swing");
  }

  document.querySelectorAll(".mat-btn").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var id = btn.getAttribute("data-mat");
      var name = btn.getAttribute("data-name") || id;
      setActive(".mat-btn", btn);
      if (matLabel) matLabel.textContent = name;
      if (id === "ink") {
        headImg.hidden = true;
        headInk.hidden = false;
      } else {
        headImg.src = assetBase + "head_" + id + ".png";
        headImg.alt = name;
        headImg.hidden = false;
        headInk.hidden = true;
      }
      swingCharm();
    });
  });

  document.querySelectorAll(".charm-btn").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var id = btn.getAttribute("data-charm");
      var name = btn.getAttribute("data-name") || id;
      setActive(".charm-btn", btn);
      if (charmLabel) charmLabel.textContent = name;
      if (id === "none") {
        charmRig.hidden = true;
      } else {
        charmImg.src = assetBase + "charm_" + id + ".png";
        charmImg.alt = name;
        charmRig.hidden = false;
        swingCharm();
      }
    });
  });

  document.querySelectorAll(".paper-btn").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var color = btn.getAttribute("data-color");
      var name = btn.getAttribute("data-name") || "";
      setActive(".paper-btn", btn);
      if (paperLabel) paperLabel.textContent = name;
      if (sheet && color) {
        sheet.style.setProperty("--paper-day", color);
      }
    });
  });

  document.querySelectorAll(".wb-mode-btn").forEach(function (btn) {
    btn.addEventListener("click", function () {
      var mode = btn.getAttribute("data-mode");
      setActive(".wb-mode-btn", btn);
      stage.setAttribute("data-mode", mode);
      swingCharm();
    });
  });
})();

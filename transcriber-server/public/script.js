document.documentElement.classList.add("js");

const year = document.querySelector("[data-year]");
if (year) year.textContent = new Date().getFullYear();

// Appearance: System follows the device; Light and Dark are remembered in this browser.
const themeControl = document.querySelector("[data-theme-control]");
const themeSelect = document.querySelector("[data-theme-select]");
const themeColors = { light: "#ffffff", dark: "#191918" };

function applyTheme(choice) {
  const root = document.documentElement;
  const forced = choice === "light" || choice === "dark";
  if (forced) root.dataset.theme = choice;
  else delete root.dataset.theme;
  for (const meta of document.querySelectorAll('meta[name="theme-color"]')) {
    meta.content = forced ? themeColors[choice] : meta.media.includes("dark") ? themeColors.dark : themeColors.light;
  }
}

if (themeControl && themeSelect) {
  let saved = null;
  try { saved = localStorage.getItem("kotoba-theme"); } catch {}
  themeSelect.value = saved === "light" || saved === "dark" ? saved : "system";
  applyTheme(themeSelect.value);
  themeControl.hidden = false;
  themeSelect.addEventListener("change", () => {
    const choice = themeSelect.value;
    applyTheme(choice);
    try {
      if (choice === "system") localStorage.removeItem("kotoba-theme");
      else localStorage.setItem("kotoba-theme", choice);
    } catch {}
  });
}

const header = document.querySelector("[data-site-header]");
if (header) {
  const updateHeader = () => { header.dataset.scrolled = String(window.scrollY > 0); };
  updateHeader();
  window.addEventListener("scroll", updateHeader, { passive: true });
}

// The headline pill changes word once, within five seconds, and then rests on "yours."
const pill = document.querySelector("[data-pill]");
const pillWord = document.querySelector("[data-pill-word]");
const pillSteps = [["stick.", "yellow"], ["count.", "green"], ["yours.", "red"]];
if (pill && pillWord && !window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
  pillSteps.forEach(([word, tone], index) => {
    window.setTimeout(() => {
      const from = pill.getBoundingClientRect().width;
      pillWord.textContent = word;
      pill.dataset.pillTone = tone;
      const to = pill.getBoundingClientRect().width;
      pill.animate([{ width: from + "px" }, { width: to + "px" }], { duration: 320, easing: "cubic-bezier(.2, .8, .2, 1)" });
      pillWord.animate([{ opacity: 0, transform: "translateY(.2em)" }, { opacity: 1, transform: "none" }], { duration: 260, easing: "ease-out" });
    }, 1100 * (index + 1));
  });
}

// The landing page uses fixed examples. It never records audio or calls the API.
const examples = {
  casual: {
    text: "明日、コーヒーでも飲みに行かない？",
    parts: [["明日", "あした"], "、コーヒーでも", ["飲", "の"], "みに", ["行", "い"], "かない？"],
    caption: "For a friend",
  },
  formal: {
    text: "明日、コーヒーを飲みに行きませんか？",
    parts: [["明日", "あした"], "、コーヒーを", ["飲", "の"], "みに", ["行", "い"], "きませんか？"],
    caption: "A polite invitation",
  },
};

const menuButton = document.querySelector(".menu-toggle");
const navigation = document.querySelector(".site-nav");

function closeMenu({ restoreFocus = false } = {}) {
  navigation.dataset.open = "false";
  menuButton.setAttribute("aria-expanded", "false");
  menuButton.setAttribute("aria-label", "Open menu");
  menuButton.querySelector("use").setAttribute("href", "assets/lucide.svg#list");
  if (restoreFocus) menuButton.focus();
}

if (menuButton && navigation) {
  menuButton.hidden = false;
  menuButton.addEventListener("click", () => {
    const isOpen = menuButton.getAttribute("aria-expanded") === "true";
    if (isOpen) return closeMenu();
    navigation.dataset.open = "true";
    menuButton.setAttribute("aria-expanded", "true");
    menuButton.setAttribute("aria-label", "Close menu");
    menuButton.querySelector("use").setAttribute("href", "assets/lucide.svg#x");
  });
  navigation.addEventListener("click", event => {
    if (event.target.closest("a")) closeMenu();
  });
  document.addEventListener("keydown", event => {
    if (event.key === "Escape" && navigation.dataset.open === "true") closeMenu({ restoreFocus: true });
  });
  window.matchMedia("(max-width: 839px)").addEventListener("change", () => closeMenu());
}

const translation = document.querySelector("[data-translation]");
const toneButtons = document.querySelectorAll("[data-tone]");
const saveButton = document.querySelector("[data-save]");
const copyButton = document.querySelector("[data-copy]");
const demoStatus = document.querySelector("[data-demo-status]");
let selectedTone = "casual";
const savedExamples = new Set();
let copyReset;

function renderSavedState() {
  const saved = savedExamples.has(selectedTone);
  saveButton.setAttribute("aria-pressed", String(saved));
  saveButton.querySelector("span").textContent = saved ? "Saved" : "Save";
  saveButton.querySelector("use").setAttribute("href", "assets/lucide.svg#" + (saved ? "heart-fill" : "heart"));
}

function renderTranslation(example) {
  const fragment = document.createDocumentFragment();
  for (const part of example.parts) {
    if (typeof part === "string") {
      fragment.append(document.createTextNode(part));
    } else {
      const ruby = document.createElement("ruby");
      const reading = document.createElement("rt");
      ruby.append(document.createTextNode(part[0]));
      reading.textContent = part[1];
      ruby.append(reading);
      fragment.append(ruby);
    }
  }
  translation.replaceChildren(fragment);
  document.querySelector("[data-tone-caption]").textContent = example.caption;
}

for (const button of toneButtons) {
  button.hidden = false;
  button.addEventListener("click", () => {
    selectedTone = button.dataset.tone;
    for (const choice of toneButtons) choice.setAttribute("aria-pressed", String(choice === button));
    renderTranslation(examples[selectedTone]);
    renderSavedState();
    demoStatus.textContent = "";
    window.clearTimeout(copyReset);
    copyButton.querySelector("span").textContent = "Copy";
  });
}

document.querySelector(".translation-actions").hidden = false;
saveButton.addEventListener("click", () => {
  if (savedExamples.has(selectedTone)) {
    savedExamples.delete(selectedTone);
    demoStatus.textContent = "Removed from this preview";
  } else {
    savedExamples.add(selectedTone);
    demoStatus.textContent = "Saved in this preview";
  }
  renderSavedState();
});

copyButton.addEventListener("click", async () => {
  const copiedTone = selectedTone;
  try {
    await navigator.clipboard.writeText(examples[copiedTone].text);
    if (selectedTone !== copiedTone) return;
    copyButton.querySelector("span").textContent = "Copied";
    demoStatus.textContent = "Japanese copied";
    window.clearTimeout(copyReset);
    copyReset = window.setTimeout(() => { copyButton.querySelector("span").textContent = "Copy"; }, 2200);
  } catch {
    demoStatus.textContent = "Select the Japanese text to copy it.";
  }
});

const wordDialog = document.querySelector(".word-dialog");
const openWord = document.querySelector("[data-open-word]");
const closeWord = document.querySelector("[data-close-word]");
openWord.hidden = false;
openWord.addEventListener("click", () => wordDialog.showModal());
closeWord.addEventListener("click", () => wordDialog.close());
wordDialog.addEventListener("click", event => {
  if (event.target !== wordDialog) return;
  const bounds = wordDialog.getBoundingClientRect();
  if (event.clientX < bounds.left || event.clientX > bounds.right || event.clientY < bounds.top || event.clientY > bounds.bottom) wordDialog.close();
});

const cards = [
  { word: "明日", reading: "あした", meaning: "tomorrow", hint: "Take a moment. You’ve seen this one." },
  { word: "言葉", reading: "ことば", meaning: "word; language", hint: "A familiar name, a useful word." },
  { word: "美味しい", reading: "おいしい", meaning: "delicious", hint: "A good word to bring to the table." },
];
const cardWord = document.querySelector("[data-card-word]");
const cardAnswer = document.querySelector("[data-card-answer]");
const cardPlaceholder = document.querySelector("[data-card-placeholder]");
const revealButton = document.querySelector("[data-reveal]");
const cardCount = document.querySelector("[data-card-count]");
const practiceStatus = document.querySelector("[data-practice-status]");
let cardIndex = 0;
let answerVisible = false;
cardAnswer.hidden = true;
cardPlaceholder.hidden = false;
revealButton.hidden = false;

function setRevealLabel(label) {
  revealButton.firstChild.textContent = label + " ";
}

revealButton.addEventListener("click", () => {
  if (answerVisible) {
    cardIndex = (cardIndex + 1) % cards.length;
    const card = cards[cardIndex];
    cardWord.textContent = card.word;
    cardAnswer.firstElementChild.textContent = card.reading;
    cardAnswer.lastElementChild.textContent = card.meaning;
    cardPlaceholder.textContent = card.hint;
    cardCount.textContent = String(cardIndex + 1).padStart(2, "0") + " / 03";
    setRevealLabel("Show answer");
    practiceStatus.textContent = "Card " + (cardIndex + 1) + " of 3. What does this word mean?";
  } else {
    setRevealLabel(cardIndex === cards.length - 1 ? "Start again" : "Next word");
    practiceStatus.textContent = cards[cardIndex].reading + ": " + cards[cardIndex].meaning;
  }
  answerVisible = !answerVisible;
  cardAnswer.hidden = !answerVisible;
  cardPlaceholder.hidden = answerVisible;
  revealButton.setAttribute("aria-expanded", String(answerVisible));
});

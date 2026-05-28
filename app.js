const personas = ["Old Money", "Starboy", "Clean Girl", "Office Siren", "Dark Academia", "Gorpcore", "Y2K"];
const categories = ["Todo", "Zapatos", "Ropa", "Accesorios"];

const knownLinkProducts = {
  "https://meli.la/2fxpdGf": {
    id: "meli-astrastar",
    name: "Zapatillas adidas Astrastar negras",
    category: "Zapatos",
    tags: ["Starboy", "Y2K", "Gorpcore"],
    signature: true,
    sourceLabel: "Mercado Libre · BRIAN REPARACIONES",
    sourceUrl: "https://meli.la/2fxpdGf",
    description: "Zapatillas negras con energía deportiva/futurista. Buen match para looks Starboy, Y2K o urbano técnico.",
    image: "https://http2.mlstatic.com/D_NQ_NP_767257-MLA97116095200_112025-O.webp",
    scores: { "Old Money": 12, Starboy: 92, Minimal: 42 },
  },
};

const products = [knownLinkProducts["https://meli.la/2fxpdGf"]];

const state = {
  personas: new Set(),
  category: "Todo",
  search: "",
  signatureOnly: false,
  sort: "match",
};

let importCounter = 1;

const elements = {
  personaFilters: document.querySelector("#personaFilters"),
  categoryFilters: document.querySelector("#categoryFilters"),
  productGrid: document.querySelector("#productGrid"),
  resultCount: document.querySelector("#resultCount"),
  searchInput: document.querySelector("#searchInput"),
  signatureOnly: document.querySelector("#signatureOnly"),
  sortSelect: document.querySelector("#sortSelect"),
  clearFilters: document.querySelector("#clearFilters"),
  linkImportForm: document.querySelector("#linkImportForm"),
  productLinkInput: document.querySelector("#productLinkInput"),
  importMessage: document.querySelector("#importMessage"),
  chatForm: document.querySelector("#chatForm"),
  chatInput: document.querySelector("#chatInput"),
  chatMessages: document.querySelector("#chatMessages"),
  chatStatus: document.querySelector("#chatStatus"),
};

const chatHistory = [];

function normalizeLink(value) {
  try {
    const url = new URL(value.trim());
    url.hash = "";
    return url.toString().replace(/\/$/, "");
  } catch {
    return "";
  }
}

function createProductFromLink(link) {
  if (knownLinkProducts[link]) {
    return { ...knownLinkProducts[link], id: `${knownLinkProducts[link].id}-${importCounter++}` };
  }

  return {
    id: `meli-link-${importCounter++}`,
    name: "Producto de Mercado Libre",
    category: "Accesorios",
    tags: ["Starboy", "Y2K"],
    signature: true,
    sourceLabel: "Mercado Libre · link agregado",
    sourceUrl: link,
    description: "Producto agregado por link. Abrilo en Mercado Libre para ver precio, variantes y disponibilidad.",
    image: "https://http2.mlstatic.com/frontend-assets/ml-web-navigation/ui-navigation/5.21.22/mercadolibre/180x180.png",
    scores: { "Old Money": 20, Starboy: 70, Minimal: 35 },
  };
}

function createFilterButtons() {
  elements.personaFilters.innerHTML = personas
    .map((persona) => `<button class="chip" type="button" data-persona="${persona}">${persona}</button>`)
    .join("");

  elements.categoryFilters.innerHTML = categories
    .map((category) => `<button class="segment ${category === "Todo" ? "active" : ""}" type="button" data-category="${category}">${category}</button>`)
    .join("");
}

function getMatchScore(product) {
  if (!state.personas.size) return Math.max(...Object.values(product.scores));
  return product.tags.reduce((score, tag) => score + (state.personas.has(tag) ? 1 : 0), 0);
}

function getFilteredProducts() {
  const term = state.search.trim().toLowerCase();
  const selectedPersonas = [...state.personas];

  return products
    .filter((product) => {
      const text = [product.name, product.category, product.description, product.sourceLabel, ...product.tags].join(" ").toLowerCase();
      const matchesPersona = !selectedPersonas.length || selectedPersonas.some((persona) => product.tags.includes(persona));
      const matchesCategory = state.category === "Todo" || product.category === state.category;
      const matchesSearch = !term || text.includes(term);
      const matchesSignature = !state.signatureOnly || product.signature;
      return matchesPersona && matchesCategory && matchesSearch && matchesSignature;
    })
    .sort((a, b) => {
      if (state.sort === "name") return a.name.localeCompare(b.name);
      if (state.sort === "persona") return Math.max(...Object.values(b.scores)) - Math.max(...Object.values(a.scores));
      return getMatchScore(b) - getMatchScore(a);
    });
}

function getChatCatalog() {
  return products.slice(0, 12).map((product) => ({
    name: product.name,
    category: product.category,
    tags: product.tags,
    signature: product.signature,
    sourceLabel: product.sourceLabel,
    sourceUrl: product.sourceUrl,
    description: product.description,
    scores: product.scores,
  }));
}

function renderProducts() {
  const filtered = getFilteredProducts();
  elements.resultCount.textContent = `${filtered.length} ${filtered.length === 1 ? "producto" : "productos"}`;

  if (!filtered.length) {
    elements.productGrid.innerHTML = `<div class="no-results">No hay productos con esos filtros.</div>`;
    return;
  }

  elements.productGrid.innerHTML = filtered
    .map(
      (product) => `
        <article class="product-card">
          <div class="product-image" style="--image: url('${product.image}')">
            <div class="badge-row">
              <span class="badge market">Link real</span>
              ${product.tags.map((tag) => `<span class="badge">${tag}</span>`).join("")}
            </div>
          </div>
          <div class="product-body">
            <div>
              <p class="source-name">${product.sourceLabel}</p>
              <h3>${product.name}</h3>
            </div>
            <p class="description">${product.description}</p>
            <div class="persona-bars">
              <span>Old Money <meter min="0" max="100" value="${product.scores["Old Money"]}"></meter></span>
              <span>Starboy <meter min="0" max="100" value="${product.scores.Starboy}"></meter></span>
              <span>Minimal <meter min="0" max="100" value="${product.scores.Minimal}"></meter></span>
            </div>
            <a class="source-link" href="${product.sourceUrl}" target="_blank" rel="noopener noreferrer">Ver producto en Mercado Libre</a>
          </div>
        </article>
      `,
    )
    .join("");
}

function syncFilterUI() {
  elements.personaFilters.querySelectorAll("[data-persona]").forEach((button) => {
    button.classList.toggle("active", state.personas.has(button.dataset.persona));
  });

  elements.categoryFilters.querySelectorAll("[data-category]").forEach((button) => {
    button.classList.toggle("active", state.category === button.dataset.category);
  });
}

function renderAll() {
  syncFilterUI();
  renderProducts();
}

createFilterButtons();
renderAll();

elements.personaFilters.addEventListener("click", (event) => {
  const button = event.target.closest("[data-persona]");
  if (!button) return;
  const persona = button.dataset.persona;
  state.personas.has(persona) ? state.personas.delete(persona) : state.personas.add(persona);
  renderAll();
});

elements.categoryFilters.addEventListener("click", (event) => {
  const button = event.target.closest("[data-category]");
  if (!button) return;
  state.category = button.dataset.category;
  renderAll();
});

elements.searchInput.addEventListener("input", (event) => {
  state.search = event.target.value;
  renderAll();
});

elements.signatureOnly.addEventListener("change", (event) => {
  state.signatureOnly = event.target.checked;
  renderAll();
});

elements.sortSelect.addEventListener("change", (event) => {
  state.sort = event.target.value;
  renderAll();
});

elements.clearFilters.addEventListener("click", () => {
  state.personas.clear();
  state.category = "Todo";
  state.search = "";
  state.signatureOnly = false;
  state.sort = "match";
  elements.searchInput.value = "";
  elements.signatureOnly.checked = false;
  elements.sortSelect.value = "match";
  renderAll();
});

elements.linkImportForm.addEventListener("submit", (event) => {
  event.preventDefault();
  const link = normalizeLink(elements.productLinkInput.value);

  if (!link) {
    elements.importMessage.textContent = "Pega un link válido.";
    return;
  }

  products.unshift(createProductFromLink(link));
  elements.productLinkInput.value = "";
  elements.importMessage.textContent = knownLinkProducts[link] ? "Producto mostrado con imagen real." : "Link mostrado como producto.";
  renderAll();
});

elements.chatForm.addEventListener("submit", async (event) => {
  event.preventDefault();

  const message = elements.chatInput.value.trim();
  if (!message) return;

  appendChatBubble("user", message);
  chatHistory.push({ role: "user", content: message });
  elements.chatInput.value = "";
  setChatLoading(true);

  try {
    const response = await fetch("/api/chat", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        messages: [{ role: "user", content: message }],
        catalog: getChatCatalog().slice(0, 4),
      }),
    });
    const data = await response.json();

    if (!response.ok) {
      throw new Error(data.error || "No pude conectar con Cerebras.");
    }

    const reply = data.content || "No recibí respuesta.";
    appendChatBubble("bot", reply);
    chatHistory.push({ role: "assistant", content: reply });
  } catch (error) {
    const fallback = error.message && error.message.toLowerCase().includes("bad request")
      ? "El asistente de estilo no pudo responder ahora. Probá con una pregunta más corta o una prenda específica."
      : error.message || "No pude conectar con Cerebras.";
    appendChatBubble("bot", fallback);
  } finally {
    setChatLoading(false);
  }
});

function appendChatBubble(role, content) {
  const bubble = document.createElement("div");
  bubble.className = `chat-bubble ${role === "user" ? "user" : "bot"}`;
  bubble.textContent = content;
  elements.chatMessages.append(bubble);
  elements.chatMessages.scrollTop = elements.chatMessages.scrollHeight;
}

function setChatLoading(isLoading) {
  elements.chatInput.disabled = isLoading;
  elements.chatForm.querySelector("button").disabled = isLoading;
  elements.chatStatus.textContent = isLoading ? "Pensando..." : "";
}

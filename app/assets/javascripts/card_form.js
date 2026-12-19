// Card entry on our own pages (shared/_card_form). Two ways, picked by the server:
//   default          Stripe's single card line (Card Element): the browser turns the card into a Stripe
//                    PaymentMethod on the right account and sends us only its id (payment_method_id).
//   ownFields: true  our own card inputs (CARD_FIELDS=own): the typed card is sent to our server.
// Either way we POST to intentUrl and the server answers with next_url (done), redirect_url (the bank's
// 3-D Secure page, which comes back to the page's return URL) or error.
// Options: root, intentUrl, account (connected account id, blank for the platform), publishableKey, collectAddress,
//   billingDetails ({email, phone} saved on the card with the name on card and the address typed on the page).
(function () {
  function csrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : "";
  }

  function luhnOk(digits) {
    var sum = 0, flip = false;
    for (var i = digits.length - 1; i >= 0; i--) {
      var d = parseInt(digits.charAt(i), 10);
      if (flip) { d *= 2; if (d > 9) d -= 9; }
      sum += d; flip = !flip;
    }
    return sum % 10 === 0;
  }

  function shown(message) { return { shown: message }; }

  window.CardForm = {
    mount: function (o) {
      var root = document.getElementById(o.root);
      if (!root || root.getAttribute("data-mounted")) return;
      root.setAttribute("data-mounted", "1");

      var form = root.querySelector("form");
      var button = root.querySelector("[data-card-submit]");
      var errorBox = root.querySelector("[data-card-error]");
      var label = button.textContent;
      function field(name) { return root.querySelector('[data-card="' + name + '"]'); }
      function addr(name) { var el = root.querySelector('[data-addr="' + name + '"]'); return el ? el.value.trim() : ""; }

      function fail(message) {
        errorBox.textContent = message || "Something went wrong. Please refresh the page and try again.";
        button.disabled = false;
        button.textContent = label;
      }

      // Billing details saved on the card: name on card, the address typed on the page, email and phone
      function billingDetails(shipping) {
        var b = {}, given = o.billingDetails || {};
        var name = field("name").value.trim() || (shipping && shipping.name);
        if (name) b.name = name;
        if (given.email) b.email = given.email;
        if (given.phone) b.phone = given.phone;
        if (shipping) {
          var a = {};
          for (var k in shipping.address) if (shipping.address[k]) a[k] = shipping.address[k];
          b.address = a;
        }
        return b;
      }

      // How the card leaves the page: a Promise of the request body's card part
      var cardPart;
      if (o.ownFields) {
        field("number").addEventListener("input", function () {
          var digits = this.value.replace(/\D/g, "").slice(0, 19);
          this.value = digits.replace(/(\d{4})(?=\d)/g, "$1 ");
        });
        field("exp").addEventListener("input", function () {
          var digits = this.value.replace(/\D/g, "").slice(0, 4);
          this.value = digits.length > 2 ? digits.slice(0, 2) + " / " + digits.slice(2) : digits;
        });
        cardPart = function (billing) {
          var number = field("number").value.replace(/\D/g, "");
          var exp = field("exp").value.replace(/\D/g, "");
          var cvc = field("cvc").value.trim();
          if (number.length < 12 || number.length > 19 || !luhnOk(number)) return Promise.reject(shown("Please check the card number."));
          if (exp.length !== 4 || +exp.slice(0, 2) < 1 || +exp.slice(0, 2) > 12) return Promise.reject(shown("Please enter the expiry date as MM / YY."));
          if (!/^\d{3,4}$/.test(cvc)) return Promise.reject(shown("Please check the CVC."));
          return Promise.resolve({ card: { number: number, exp_month: exp.slice(0, 2), exp_year: exp.slice(2), cvc: cvc, name: billing.name || "" }, billing: billing });
        };
      } else {
        var stripe = o.account ? Stripe(o.publishableKey, { stripeAccount: o.account }) : Stripe(o.publishableKey);
        var card = stripe.elements().create("card", {
          hidePostalCode: true,
          style: { base: { fontSize: "15px", color: "#333", "::placeholder": { color: "#999" } }, invalid: { color: "#c62828" } }
        });
        card.mount(root.querySelector("[data-card-element]"));
        card.on("change", function (event) { errorBox.textContent = event.error ? event.error.message : ""; });
        cardPart = function (billing) {
          return stripe.createPaymentMethod({ type: "card", card: card, billing_details: billing })
            .then(function (result) {
              if (result.error) throw shown(result.error.message);
              return { payment_method_id: result.paymentMethod.id };
            });
        };
      }

      form.addEventListener("submit", function (event) {
        event.preventDefault();
        if (button.disabled) return;
        errorBox.textContent = "";

        var shipping = null;
        if (o.collectAddress) {
          shipping = { name: addr("name"), address: { line1: addr("line1"), line2: addr("line2"), city: addr("city"), state: addr("state"), postal_code: addr("postal_code"), country: addr("country") } };
          if (!shipping.name || !shipping.address.line1 || !shipping.address.city || !shipping.address.postal_code) return fail("Please complete your address.");
        }

        button.disabled = true;
        button.textContent = "Processing...";
        cardPart(billingDetails(shipping)).then(function (body) {
          body.shipping = shipping;
          var note = root.querySelector("[data-note]");
          if (note) body.note = note.value;
          return fetch(o.intentUrl, {
            method: "POST",
            credentials: "same-origin",
            headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": csrfToken() },
            body: JSON.stringify(body)
          });
        }).then(function (response) {
          return response.json().catch(function () { return {}; });
        }).then(function (data) {
          var next = data.next_url || data.redirect_url;
          if (next) { window.location = next; return; }
          if (o.ownFields) field("cvc").value = "";
          fail(data.error);
        }).catch(function (error) {
          fail(error && error.shown);
        });
      });
    }
  };
})();

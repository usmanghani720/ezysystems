// On-site card entry with Stripe's Payment Element (replaces Stripe Checkout).
// Pages render shared/_card_form, which calls CardForm.mount with:
//   mode "setup" (save a card) or "payment"; account (connected account id, blank for the platform);
//   intentUrl (POST, returns {client_secret}) or clientSecret (an existing intent, e.g. an invoice);
//   returnUrl (where the browser goes when Stripe has finished); amount/currency; setupFutureUsage;
//   collectAddress + addressDefaults (shipping address, saved on the Stripe customer).
(function () {
  var COUNTRIES = ["US", "ID", "AU", "SG"]; // same list Stripe Checkout used

  function csrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : "";
  }

  function withParam(url, key, value) {
    return url + (url.indexOf("?") >= 0 ? "&" : "?") + key + "=" + encodeURIComponent(value);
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

      var stripe = o.account ? Stripe(o.publishableKey, { stripeAccount: o.account }) : Stripe(o.publishableKey);
      var options = { appearance: { theme: "stripe" } };
      if (o.clientSecret) {
        options.clientSecret = o.clientSecret;
      } else {
        options.mode = o.mode;
        options.currency = o.currency;
        options.paymentMethodTypes = ["card"];
        if (o.mode === "payment") options.amount = o.amount;
        if (o.setupFutureUsage) options.setupFutureUsage = o.setupFutureUsage;
      }
      var elements = stripe.elements(options);
      elements.create("payment").mount(root.querySelector("[data-card-payment]"));

      var address = null;
      if (o.collectAddress) {
        var addressOptions = { mode: "shipping", allowedCountries: COUNTRIES };
        if (o.addressDefaults) addressOptions.defaultValues = o.addressDefaults;
        address = elements.create("address", addressOptions);
        address.mount(root.querySelector("[data-card-address]"));
      }

      function fail(message) {
        errorBox.textContent = message || "Something went wrong. Please refresh the page and try again.";
        button.disabled = false;
        button.textContent = label;
      }

      function fetchSecret(shipping) {
        if (o.clientSecret) return Promise.resolve(o.clientSecret);
        return fetch(o.intentUrl, {
          method: "POST",
          credentials: "same-origin",
          headers: { "Content-Type": "application/json", "Accept": "application/json", "X-CSRF-Token": csrfToken() },
          body: JSON.stringify({ shipping: shipping })
        }).then(function (response) {
          return response.json().catch(function () { return {}; }).then(function (data) {
            if (!response.ok || !data.client_secret) throw shown(data.error);
            return data.client_secret;
          });
        });
      }

      form.addEventListener("submit", function (event) {
        event.preventDefault();
        if (button.disabled) return;
        errorBox.textContent = "";
        button.disabled = true;
        button.textContent = "Processing...";

        var shipping = null;
        elements.submit().then(function (result) {
          if (result.error) throw shown(result.error.message);
          return address ? address.getValue() : null;
        }).then(function (result) {
          if (address) {
            if (!result.complete) throw shown("Please complete your address.");
            shipping = result.value;
          }
          return fetchSecret(shipping);
        }).then(function (secret) {
          var args = { elements: elements, clientSecret: secret, confirmParams: { return_url: o.returnUrl }, redirect: "if_required" };
          return o.mode === "setup" ? stripe.confirmSetup(args) : stripe.confirmPayment(args);
        }).then(function (result) {
          if (result.error) throw shown(result.error.message);
          var intent = result.setupIntent || result.paymentIntent;
          window.location = withParam(o.returnUrl, o.mode === "setup" ? "setup_intent" : "payment_intent", intent.id);
        }).catch(function (error) {
          fail(error && error.shown);
        });
      });
    }
  };
})();

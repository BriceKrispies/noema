# Nested regions

A Markdown code block holds HTML, and that HTML holds a script and a style attribute: the script's JavaScript is a
region of the HTML region, which is a region of the Markdown file.

```html
<!DOCTYPE html>
<p style="color:red" onclick="go(&quot;a&quot;)">nested</p>
<script type="module">let a = 1;</script>
```

```js
const page = html`<p class=${c}>x</p>`;
```

```text
plain text is not a region
```

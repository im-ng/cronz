<script setup>
import { onMounted, watch } from "vue";
import { useData, useRoute } from "vitepress";
import DefaultTheme from "vitepress/theme";

const { Layout } = DefaultTheme;
const route = useRoute();
const { site } = useData();

const is_home = () =>
  route.path === site.value.base || route.path === site.value.base + "index.html";
const sync_home = () => {
  if (typeof document === "undefined") {
    return;
  }
  document.documentElement.classList.toggle("is-home", is_home());
};

sync_home();
watch(() => route.path, sync_home);

// The title comes from config. Wrapping its trailing dot lets CSS blink it on
// the landing page, the same way the failsafe docs mark their wordmark.
onMounted(() => {
  const title = document.querySelector(".VPNavBarTitle .title");
  const span = title && title.querySelector("span");
  if (span && span.textContent && span.textContent.endsWith(".") && !span.querySelector(".nav-dot")) {
    span.innerHTML = span.textContent.slice(0, -1) + '<span class="nav-dot">.</span>';
  }
});
</script>

<template>
  <Layout />
</template>

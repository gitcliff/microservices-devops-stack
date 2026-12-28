module.exports = {
  extends: ["@commitlint/config-conventional"],
  rules: {
    // Allow longer bodies for automated release commits
    "body-max-line-length": [0, "always"],
    "footer-max-line-length": [0, "always"],
  },
};

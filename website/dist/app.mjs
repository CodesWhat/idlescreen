// Copy buttons for the Homebrew command. Everything else on the page is static.
const errors = document.querySelectorAll('.copy-error');
document.addEventListener('click', () => {
  for (const error of errors) error.textContent = '';
}, true);

for (const button of document.querySelectorAll('[data-copy]')) {
  // Hidden in the HTML, since it does nothing without this script.
  button.hidden = false;
  button.addEventListener('click', async () => {
    const source = document.querySelector(button.dataset.copy);
    try {
      await navigator.clipboard.writeText(source.textContent.trim());
      button.textContent = 'Copied';
      setTimeout(() => { button.textContent = 'Copy'; }, 1800);
    } catch {
      button.closest('.cmd').nextElementSibling.textContent = 'Select the command and copy it.';
    }
  });
}

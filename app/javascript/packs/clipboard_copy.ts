/* eslint-disable @typescript-eslint/no-non-null-assertion */
const COPY_BUTTON_SELECTOR = '.pf-c-button[aria-label="Copy to clipboard"]'

document.addEventListener('click', (event) => {
  const button = (event.target as HTMLElement).closest<HTMLElement>(COPY_BUTTON_SELECTOR)
  if (!button) {
    return
  }

  const container = button.closest<HTMLDivElement>('.pf-c-clipboard-copy')!
  const { value } = container.querySelector<HTMLInputElement>('.pf-c-clipboard-copy input')!
  const icon = container.querySelector<HTMLElement>('.fas.fa-copy')

  if (!icon) {
    return
  }

  navigator.clipboard.writeText(value)
    .then(() => {
      icon.classList.replace('fa-copy', 'fa-clipboard-check')

      setTimeout(() => {
        icon.classList.replace('fa-clipboard-check', 'fa-copy')
      }, 1000)
    })
    .catch(console.error)
})

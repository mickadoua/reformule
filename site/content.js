/* Reformule on the shared kit: adds the dm-consulting.tech link, the French version and the Apache-2.0 footer. Requirements, privacy and download lines by Léa (DMC-630). */
window.SITE = {
  name: 'Reformule', logo: 'logo.svg',
  repo: 'https://github.com/mickadoua/reformule',
  dmcPage: { en: 'https://www.dm-consulting.tech/en/open-source/reformule', fr: 'https://www.dm-consulting.tech/fr/open-source/reformule' },
  common: { license: 'Apache-2.0', licenseUrl: 'https://github.com/mickadoua/reformule/blob/main/LICENSE' },
  download: { build: 'https://github.com/mickadoua/reformule#install' }, // no signed app: building from source (Apple Developer account = level 3)
  shots: [{ src: 'carte-clair.png', srcDark: 'carte-sombre.png', wide: true }, { src: 'carte-automatique.png', wide: true }],
  i18n: {
    en: { tagline: 'Better text, formatting intact', eyebrow: 'macOS app · Apache-2.0',
      h1: 'Better text, <em>formatting intact.</em>',
      lede: 'Reformule corrects and rephrases the text of any field on macOS, from a shortcut, a right-click, or on its own when you stop typing. Only the changed words are replaced.',
      shotCaptions: ['Suggestion card: deletions struck through, additions highlighted', 'Automatic correction: the changes are shown before they are applied'],
      featuresKicker: 'Usage', featuresTitle: 'Right where the text already is.', featuresIntro: 'No copying to another tool and back: the correction happens in the field you are typing in.',
      features: [
        { icon: 'keys', title: 'Keyboard shortcut', text: 'Right ⌘ + / by default, or any combination. Corrects the selection, or the whole field, and shows the changes in a card first.' },
        { icon: 'bolt', title: 'Automatic', text: 'In the programs you choose, mistakes are fixed when you stop typing. The changes are shown first, and Esc cancels them.' },
        { icon: 'text', title: 'Right-click', text: 'Two entries in the Services menu: correct and rephrase, or correct only. The clipboard comes back as it was.' },
        { icon: 'shield', title: 'Structure protected', text: 'Only the changed words are replaced when the app allows it. URLs and code are swapped for tokens.' }],
      downloadTitle: 'Build it yourself', downloadIntro: 'Build it from source: one command, no paid Apple account needed.',
      buildText: 'Clone the repository and follow the build steps.', downloadNote: 'Requires macOS 26 on Apple silicon and a model: Claude Code, a local model with Ollama or LM Studio, or an API key (OpenAI, Mistral, Gemini, OpenRouter). Your text goes to the provider you choose, and stays on your Mac with a local model. In automatic mode, it is sent at every pause.' },
    fr: { tagline: 'De meilleurs textes, mise en forme intacte', eyebrow: 'Appli macOS · Apache-2.0',
      h1: 'De meilleurs textes, <em>mise en forme intacte.</em>',
      lede: 'Reformule corrige et reformule le texte de n’importe quel champ sur macOS, par un raccourci, un clic droit, ou toute seule quand vous arrêtez d’écrire. Seuls les mots modifiés sont remplacés.',
      shotCaptions: ['Carte de suggestion : suppressions barrées, ajouts surlignés', 'Correction automatique : les changements s’affichent avant d’être appliqués'],
      featuresKicker: 'Usage', featuresTitle: 'Là où se trouve déjà le texte.', featuresIntro: 'Pas de copier-coller vers un autre outil : la correction se fait dans le champ où vous écrivez.',
      features: [
        { icon: 'keys', title: 'Raccourci clavier', text: '⌘ droit + / par défaut, ou toute combinaison. Corrige la sélection ou tout le champ, et montre les changements dans une carte d’abord.' },
        { icon: 'bolt', title: 'Automatique', text: 'Dans les programmes choisis, les fautes sont corrigées quand vous arrêtez d’écrire. Les changements s’affichent d’abord, Échap les annule.' },
        { icon: 'text', title: 'Clic droit', text: 'Deux entrées dans le menu Services : corriger et reformuler, ou corriger seulement. Le presse-papiers revient comme avant.' },
        { icon: 'shield', title: 'Structure protégée', text: 'Seuls les mots modifiés sont remplacés quand l’app le permet. URL et code deviennent des jetons.' }],
      downloadTitle: 'À compiler soi-même', downloadIntro: 'Compilez-la depuis les sources : une commande, sans compte Apple payant.',
      buildText: 'Clonez le dépôt et suivez les étapes de compilation.', downloadNote: 'Demande macOS 26 sur Apple silicon et un modèle : Claude Code, un modèle local avec Ollama ou LM Studio, ou une clé API (OpenAI, Mistral, Gemini, OpenRouter). Votre texte va au fournisseur choisi, et reste sur votre Mac avec un modèle local. En automatique, il part à chaque pause.' }
  }
};

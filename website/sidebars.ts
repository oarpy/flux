import type {SidebarsConfig} from '@docusaurus/plugin-content-docs';

const sidebars: SidebarsConfig = {
  tutorialSidebar: [
    'Overview',
    'installation/installation',
    {
      type: 'category',
      label: 'Configure',
      collapsible: false,
      items: [
        'configure/Configure',
        'configure/Keybindings',
        {
          type: 'category',
          label: 'Compositors',
          collapsible: false,
          items: [
            'configure/compositors/hyprland',
            'configure/compositors/niri',
            'configure/compositors/sway',
            'configure/compositors/mango',
            'configure/compositors/umbriel',
          ],
        },
      ],
    },
    {
      type: 'category',
      label: 'Components',
      collapsible: false,
      items: [
        'components/flux-audio',
        'components/flux-core',
        'components/flux-gamma',
      ],
    },
    {
      type: 'category',
      label: 'CLI',
      collapsible: false,
      items: [
        'cli/client',
        'cli/daemon',
      ],
    },
    'telemetry',
    'FAQ',
  ],
};

export default sidebars;

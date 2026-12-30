/** Everything the presentation says. Edit texts here — layout and animation live in the other files. */

export const TEAM = [
  {
    initials: 'NC',
    name: 'Nicolas Cristofolli',
    lines: [
      'Formado em Sistemas de Informação pela Unisinos',
      'Dois anos de experiência pela Dell Technologies',
      'Experiência na construção de softwares e aplicativos',
      'Mais de seis anos com experiência em TI',
    ],
  },
  {
    initials: 'VC',
    name: 'Vinicius Castelan',
    // TODO: trocar pelo texto real do Vinicius.
    lines: ['Lorem ipsum dolor sit amet, consectetur adipiscing elit', 'Sed do eiusmod tempor incididunt ut labore et dolore magna aliqua'],
  },
];

/** x/y: % of the screen (landscape), px/py: portrait. */
export const QUESTIONS = [
  { t: 'Qual é a senha do Wi-Fi?', x: 7, y: 17, px: 5, py: 13, r: -4 },
  { t: 'Que horas começa o café?', x: 70, y: 13, px: 38, py: 20, r: 3 },
  { t: 'Onde fica a academia?', x: 3, y: 41, px: 4, py: 27, r: 2 },
  { t: 'Tem alguma coisa hoje à noite?', x: 72, y: 37, px: 30, py: 61, r: -3 },
  { t: 'Pode mandar mais toalhas?', x: 8, y: 65, px: 5, py: 67.5, r: 4 },
  { t: 'O spa precisa reservar?', x: 76, y: 62, px: 44, py: 74, r: 2 },
  { t: 'Até que horas é o check-out?', x: 19, y: 83, px: 8, py: 80, r: -2 },
  { t: 'A piscina é aquecida?', x: 57, y: 84, px: 45, py: 86, r: -3 },
];

export type Pain = { tab: string; pain: string; why: string; how: string; path: string };
export const PAINS: Pain[] = [
  {
    tab: 'Perguntas repetidas',
    pain: 'A recepção responde a mesma pergunta o dia inteiro.',
    why: 'Cada ligação sobre o Wi-Fi tira atenção de quem está no balcão fazendo check-in.',
    how: 'Wi-Fi, horários e mapa ficam a um toque. O que ainda precisa de gente chega pronto no WhatsApp.',
    path: '@wifi',
  },
  {
    tab: 'Papel desatualizado',
    pain: 'O folheto do quarto envelhece no dia em que é impresso.',
    why: 'Mudou o horário do jantar? Ou reimprime tudo, ou o hóspede encontra a porta fechada.',
    how: 'O hotel edita no painel e o portal mostra o que está aberto agora, sem reimprimir nada.',
    path: 'servicos',
  },
  {
    tab: 'Programação invisível',
    pain: 'O hóspede só descobre o evento depois que ele acabou.',
    why: 'Música, degustação e trilha custam dinheiro. Sem público, viram só despesa.',
    how: 'A agenda do dia fica no celular, com lembrete na agenda do hóspede e avisos ao vivo na tela inicial.',
    path: 'programacao',
  },
  {
    tab: 'Gestão no escuro',
    pain: 'Ninguém sabe o que o hóspede realmente procura.',
    why: 'Sem dado, a decisão sobre cardápio, equipe e programação vira palpite.',
    how: 'Relatórios mostram o que foi mais clicado, pedido e salvo, por dia e por horário, sem identificar ninguém.',
    path: '',
  },
];

export const ARRIVAL = [
  { t: 'Aproxima ou escaneia', d: 'O display tem NFC e QR Code. Fica no quarto, no balcão, no restaurante.' },
  { t: 'Abre na hora', d: 'É uma página, não um aplicativo. Nada para baixar, nenhum cadastro.' },
  { t: 'Resolve sozinho', d: 'E, quando precisa de alguém, chama a recepção pelo WhatsApp.' },
];

export const GUEST_SCREENS = [
  { label: 'Início', d: 'Atalhos e avisos do dia', path: '' },
  { label: 'Horários e serviços', d: 'O que está aberto agora', path: 'servicos' },
  { label: 'Programação', d: 'A agenda da semana', path: 'programacao' },
  { label: 'Mapa interativo', d: 'Onde fica cada coisa', path: 'mapa' },
  { label: 'Wi-Fi', d: 'Senha copiada com um toque', path: '@wifi' },
  { label: 'Falar com a recepção', d: 'Pedidos prontos no WhatsApp', path: '@contato' },
];

export const PANEL_VIEWS = [
  { id: 'identity', t: 'Identidade', d: 'Nome, logo, cores, contato e Wi-Fi.' },
  { id: 'events', t: 'Programação', d: 'A agenda da semana, com rascunhos antes de publicar.' },
  { id: 'map', t: 'Mapa', d: 'Pontos posicionados com um clique sobre o mapa.' },
  { id: 'reports', t: 'Relatórios', d: 'O que os hóspedes procuram. Na imagem, dados de exemplo.' },
] as const;

export const TRUST = [
  { t: 'Login em duas etapas', d: 'Senha e código no celular são obrigatórios para editar.' },
  { t: 'Relatórios anônimos', d: 'Nenhum nome, telefone ou número de quarto é guardado.' },
  { t: 'Histórico de versões', d: 'Alguém apagou algo? Volta para a versão anterior.' },
  { t: 'Cada hotel no seu espaço', d: 'A equipe só acessa e edita o próprio hotel.' },
];

export const ROLLOUT = [
  { t: 'Nós criamos', d: 'Abrimos o espaço do hotel na plataforma e enviamos o acesso da equipe.' },
  { t: 'Nós preenchemos', d: 'Colocamos contato, Wi-Fi, fotos e horários. O portal já nasce pronto.' },
  { t: 'O hóspede usa', d: 'Displays com QR Code e NFC nos quartos e áreas comuns.' },
  { t: 'Vocês atualizam', d: 'No dia a dia, a equipe muda avisos, horários e programação pelo painel.' },
];

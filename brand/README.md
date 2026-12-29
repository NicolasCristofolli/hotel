# Identidade visual — Hotel Guia

Abra **`guia-de-marca.html`** no navegador para comparar os quatro conceitos lado a lado.

| Conceito  | Ideia                                                                                            |
| --------- | ------------------------------------------------------------------------------------------------ |
| `cloche`  | Cloche (tampa de serviço) espiando com olhinhos + "hotelguia" em Fredoka + "o que vai ser hoje?" |
| `sino`    | "hotelguia" em DM Serif Display com o pingo do i virando sino de recepção                        |
| `hibrido` | Ícone da cloche + tipografia do sino (pingo do i normal)                                         |
| `chave`   | Alfinete de mapa com buraco de fechadura + "hotel guia" em Outfit                                |

Cada conceito, em `conceitos/<conceito>/`, tem:

| Pasta        | Conteúdo                                                                             |
| ------------ | ------------------------------------------------------------------------------------ |
| `logo/`      | Logo principal, vertical (exceto sino) e símbolo — claro e escuro (SVG + PNG)        |
| `icone/`     | Ícone de app (1024/512/192/180 px), versão quadrada para lojas e favicon             |
| `impressao/` | Botton 58 mm e acrílico 10×15 cm: SVG, **PDF vetorial para a gráfica** e PNG 300 dpi |

`fontes/` traz Outfit, Fredoka, DM Serif Display e Cormorant Garamond (licença OFL, uso comercial livre).

Cada peça de impressão tem um arquivo `-guias` (magenta = corte/sangria, azul = tamanho final, verde = área segura,
tracejado magenta no acrílico = onde colar a etiqueta NFC). **Mande para a gráfica o arquivo sem `-guias`.**

## Arte personalizada por hotel

```bash
pip install fonttools brotli qrcode uharfbuzz
python3 brand/gerar.py --conceito hibrido --hotel vale-sereno --nome "Pousada Vale Sereno"
node brand/exportar.mjs
```

Gera em `conceitos/<conceito>/impressao/hoteis/<id>/` o botton com o nome do hotel no arco e o acrílico com nome + QR Code de
`hotelguia.com.br/<id>` (sem `--conceito`, gera para todos). Sem argumentos, `gerar.py` refaz tudo.

## Especificações para a gráfica

**Botton 58 mm** — arte circular de 70 mm (6 mm dobram para trás), área segura de 48 mm.
⚠️ Botton comum tem fundo de metal, e metal bloqueia NFC. Peça etiqueta **NFC anti-metal** (NTAG213/215 com camada
de ferrite) colada atrás, ou use botton com fundo plástico.

**Acrílico 10 × 15 cm** — arte 106 × 156 mm (3 mm de sangria), margem segura de 5 mm. A etiqueta NFC (NTAG213, ≥ 25 mm)
vai atrás do círculo escuro. Impressão UV direta ou adesivo atrás do acrílico transparente.

Grave nas etiquetas um **registro de URL** com o endereço do hotel (ex.: `https://hotelguia.com.br/vale-sereno`) usando
o app NFC Tools e, depois de testar, bloqueie a gravação para ninguém alterar.

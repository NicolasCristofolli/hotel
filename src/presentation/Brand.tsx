import type { SVGProps } from 'react';

/** Horizontal logo ("Hotel" with the bell as the "o" + underlined "GUIA"), redrawn as vectors from the brand sheet. */
export function Logo({ cut, ...props }: SVGProps<SVGSVGElement> & { cut: string }) {
  return (
    <svg viewBox="50 45 1908 268" fill="currentColor" role="img" aria-label="Hotel Guia" {...props}>
      <path d="M56 98H100V177H182V98H226V306H182V215H100V306H56Z" />
      <g transform="translate(118.2 23.5) scale(.2371)">
        <BellPaths cut={cut} />
      </g>
      <path d="M464 98H508V142H627V180H508V248Q508 262 522 262H633V306H510A46 46 0 0 1 464 260Z" />
      <path
        fillRule="evenodd"
        d="M837 306H752C700 306 668 274 668 223C668 172 700 140 752 140C785 140 808 155 821 175C830 190 834 205 834 220L720 246C727 257 738 262 752 262H837ZM712 229L791 211C787 192 773 180 752 180C727 180 712 197 712 222Z"
      />
      <path d="M871 51H918V248C918 260 923 265 935 265H956V306H910C880 306 871 290 871 262Z" />
      <path d="M1175 97V113H1128C1092 113 1068 140 1068 184C1068 230 1092 255 1128 255H1167V175H1185V271H1128C1080 271 1052 238 1052 184C1052 130 1080 97 1128 97Z" />
      <path d="M1343 100H1359V205C1359 238 1378 255 1408 255C1440 255 1457 238 1457 205V100H1473V268H1457L1458 252C1448 264 1430 271 1408 271C1367 271 1343 247 1343 208Z" />
      <path d="M1638 100H1655V268H1638Z" />
      <path
        fillRule="evenodd"
        d="M1821 268V160C1821 120 1847 97 1886 97C1926 97 1951 120 1951 160V268H1935V204H1837V268ZM1837 190H1935V160C1935 130 1915 113 1886 113C1857 113 1837 130 1837 160Z"
      />
      <path d="M1052 291H1951V306H1052Z" />
    </svg>
  );
}

/** The bell, in the brand sheet's own coordinates (514–1417 × 492–1192). `cut` is the colour behind it. */
function BellPaths({ cut }: { cut: string }) {
  return (
    <>
      <path d="M867 590A99 98 0 0 1 1064 590C1064 600 1055 608 1044 607Q965 594 886 607C875 609 867 600 867 590Z" />
      <path d="M594 1077V980C594 770 740 624 965 624C1190 624 1337 770 1337 980V1074C1380 1097 1417 1138 1417 1175A17 17 0 0 1 1400 1192H531A17 17 0 0 1 514 1175C514 1138 550 1101 594 1077Z" />
      <path d="M681 901C697 820 750 760 826 726M661 1092H1270" fill="none" stroke={cut} strokeWidth="34" strokeLinecap="round" />
    </>
  );
}

export function Bell({ cut, ...props }: SVGProps<SVGSVGElement> & { cut: string }) {
  return (
    <svg viewBox="514 492 903 700" fill="currentColor" aria-hidden {...props}>
      <BellPaths cut={cut} />
    </svg>
  );
}

/** "Aproxime" waves from the printed pieces. */
export function Waves(props: SVGProps<SVGSVGElement>) {
  return (
    <svg viewBox="0 0 84 42" fill="none" stroke="currentColor" strokeWidth="4" strokeLinecap="round" aria-hidden {...props}>
      <path d="M3 18C25-2 59-2 81 18" />
      <path d="M14 28C30 14 54 14 70 28" />
      <path d="M25 38C35 30 49 30 59 38" />
    </svg>
  );
}

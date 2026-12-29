import Link from "next/link";

/**
 * The sign: an h that turns into a y, the two letters the name is told by. Its stems stand as letters do: from the top of
 * an h to the line, and from the height of small letters to the tail of a y. It takes the color of its text.
 */
const SIGN = "M0 0H48V56H58A58 58 0 0 1 113.430 96.940A10 10 0 0 0 132.990 94V56H180.990V208H132.990V152H122.990A58 58 0 0 1 67.560 111.060A10 10 0 0 0 48 114V152H0Z";
export const Mark = ({ size = 24, className = "" }: { size?: number; className?: string }) => (
  <svg className={`block flex-none ${className}`} width={(size * 181) / 208} height={size} viewBox="0 0 180.990 208" fill="currentColor" aria-hidden="true">
    <path d={SIGN} />
  </svg>
);

/** The app's icon as it stands on a Home Screen: the sign on white, in iOS's own shape. */
export const AppIcon = ({ size = 60, className = "" }: { size?: number; className?: string }) => (
  <svg className={`block flex-none overflow-visible ${className}`} width={size} height={size} viewBox="0 0 100 100" aria-hidden="true">
    <path fill="#fff" stroke="#000" strokeOpacity=".14" strokeWidth=".7" d="M37.45 0.00L62.55 0.00C73.33 0.00 78.72 0.00 84.53 1.84C90.87 4.14 95.86 9.13 98.16 15.47C100.00 21.28 100.00 26.67 100.00 37.45L100.00 62.55C100.00 73.33 100.00 78.72 98.16 84.53C95.86 90.87 90.87 95.86 84.53 98.16C78.72 100.00 73.33 100.00 62.55 100.00L37.45 100.00C26.67 100.00 21.28 100.00 15.47 98.16C9.13 95.86 4.14 90.87 1.84 84.53C0.00 78.72 0.00 73.33 0.00 62.55L0.00 37.45C0.00 26.67 0.00 21.28 1.84 15.47C4.14 9.13 9.13 4.14 15.47 1.84C21.28 0.00 26.67 0.00 37.45 0.00Z" />
    <path fill="#111" transform="translate(23.900 20) scale(.28846)" d={SIGN} />
  </svg>
);

/**
 * The name, set as text: "hyperanchor", lowercase, in the interface's own face, ink on paper (white on dark). It stands
 * wherever the logo stood. `size` is its font size in px. Optionally a link home.
 */
export function Wordmark({ href, size = 17, className = "" }: { href?: string; size?: number; className?: string }) {
  const name = (
    <span
      style={{ fontSize: size, letterSpacing: "-0.035em" }}
      className={`block leading-none font-semibold whitespace-nowrap text-ink select-none ${className}`}
      aria-label={href ? undefined : "Hyperanchor"}
    >
      hyperanchor
    </span>
  );
  return href ? (
    <Link href={href} aria-label="Hyperanchor home" className="no-underline">
      {name}
    </Link>
  ) : (
    name
  );
}

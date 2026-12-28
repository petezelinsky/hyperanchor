import Link from "next/link";

/**
 * The sign: an h that turns into a y, the two letters the name is told by. Its stems stand as letters do: from the top of
 * an h to the line, and from the height of small letters to the tail of a y. It takes the color of its text.
 */
export const Mark = ({ size = 24, className = "" }: { size?: number; className?: string }) => (
  <svg className={`block flex-none ${className}`} width={(size * 181) / 208} height={size} viewBox="0 0 180.990 208" fill="currentColor" aria-hidden="true">
    <path d="M0 0H48V56H58A58 58 0 0 1 113.430 96.940A10 10 0 0 0 132.990 94V56H180.990V208H132.990V152H122.990A58 58 0 0 1 67.560 111.060A10 10 0 0 0 48 114V152H0Z" />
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

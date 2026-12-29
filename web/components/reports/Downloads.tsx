"use client";

import { Download } from "@/components/icons";
import { Button } from "@/components/ui/button";
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from "@/components/ui/dropdown-menu";

// Plain links, so the browser saves the files itself.
export function Downloads({ files }: { files: { href: string; name: string; note: string }[] }) {
  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <Button variant="outline">
          <Download aria-hidden />
          Download
        </Button>
      </DropdownMenuTrigger>
      <DropdownMenuContent align="end" className="w-72 rounded-xl p-1.5">
        {files.map((file) => (
          <DropdownMenuItem key={file.href} asChild className="rounded-lg py-2">
            <a href={file.href} download>
              <span>
                <span className="block font-medium">{file.name}</span>
                <span className="text-muted-foreground block text-xs">{file.note}</span>
              </span>
            </a>
          </DropdownMenuItem>
        ))}
      </DropdownMenuContent>
    </DropdownMenu>
  );
}

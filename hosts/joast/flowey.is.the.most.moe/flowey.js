/*
    undertale flowey thing.
    Copyright (C) 2015 agm aggums

    This program is free software: you can redistribute it and/or modify
    it under the terms of the GNU General Public License as published by
    the Free Software Foundation, either version 3 of the License, or
    (at your option) any later version.

    This program is distributed in the hope that it will be useful,
    but WITHOUT ANY WARRANTY; without even the implied warranty of
    MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
    GNU General Public License for more details.

    You should have received a copy of the GNU General Public License
    along with this program.  If not, see <http://www.gnu.org/licenses/>.
*/
	myAudio = new Audio("flowey_talk.wav");
	current_character = 0;
	current_word = 0;
	text = document.getElementById("text");
	
	function run() {
		var complete_text = ["* Hiya!", "* It's me, Flowey!", "* Nice day today, huh?"];

		if (current_character < complete_text[current_word].length) {
		text.innerHTML += complete_text[current_word][current_character];
		current_character++;
		}
		else {
			text.innerHTML += "<br>";
			current_character = 0;
			if ((current_word + 1) % 2 == 0)
				text.innerHTML = "";
			if 	(typeof complete_text[current_word + 1] !== 'undefined')
				current_word++;
			else
				return;
		}
		if (text.innerHTML !== complete_text) {
			if (current_character == complete_text[current_word].length)
				setTimeout(run, 1500)
			else
				setTimeout(run, 65);
		}
		myAudio.currentTime = 0;
		myAudio.play();
	}

	document.onload = run();